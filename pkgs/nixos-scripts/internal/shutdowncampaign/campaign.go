package shutdowncampaign

import (
	"errors"
	"fmt"
	"math"
	"strconv"
	"strings"
	"time"
	"unicode"

	"github.com/glats/nixos-scripts/internal/shutdowntrial"
)

const (
	ArmNormal   = "normal"
	ArmUnload   = "unload"
	ArmNone     = "none"
	ArmInvalid  = "unload-failed"
	ArmWol      = "wol"
	ArmWolShort = "wol-short"

	AlarmPath    = "/sys/class/rtc/rtc0/wakealarm"
	PausePath    = "/var/lib/test-shutdown/campaign-paused"
	SessionsGlob = "/run/systemd/sessions/*"
	ReportPath   = "/var/lib/test-shutdown/REPORT.txt"
	ReportedPath = "/var/lib/test-shutdown/reported"
	ModulesPath  = "/proc/modules"
	UptimePath   = "/proc/uptime"

	AlarmDelay = 5 * time.Minute
	WakeEarly  = 30 * time.Second
	WakeLate   = 100 * time.Second
	CycleGrace = 120 * time.Second
	CyclePoll  = 10 * time.Second
	MaxChain   = 2
	MinSamples = 5

	RelayTimeout = 3 * time.Second
	CalDelay     = 150 * time.Second

	RelayTries     = 6
	RelayRetryWait = 5 * time.Second
	unloadSettle   = 2 * time.Second
	gpuPCI         = "/sys/bus/pci/devices/0000:01:00.0"
)

type Env interface {
	shutdowntrial.System
	Output(name string, args ...string) (string, error)
	Sleep(d time.Duration)
	Exchange(addr, msg string, timeout time.Duration) (string, error)
}

type Ctx struct {
	BootID    string
	Kernel    string
	Now       time.Time
	Rand      func(n int) int
	RelayAddr string
}

func recordSeries(log *shutdowntrial.Log, name, reason string, c Ctx) (shutdowntrial.Entry, error) {
	if name == "" {
		return shutdowntrial.Entry{}, errors.New("the series name must not be empty")
	}
	if strings.ContainsFunc(name, unicode.IsSpace) || strings.Contains(name, "/") {
		return shutdowntrial.Entry{}, fmt.Errorf("the series name %q must not contain whitespace or a slash", name)
	}
	e := shutdowntrial.Entry{Kind: "series", Time: c.Now, BootID: c.BootID, Kernel: c.Kernel, Trial: "campaign", Note: name, Reason: reason}
	if err := log.Append(e); err != nil {
		return shutdowntrial.Entry{}, fmt.Errorf("record series: %w", err)
	}
	return e, nil
}

func StartSeries(log *shutdowntrial.Log, name string, c Ctx) (shutdowntrial.Entry, error) {
	return recordSeries(log, name, "", c)
}

func EnsureSeries(log *shutdowntrial.Log, name string, c Ctx) (bool, error) {
	if name == "" {
		return false, nil
	}
	entries, err := log.Read()
	if err != nil {
		return false, fmt.Errorf("read history: %w", err)
	}
	for _, e := range entries {
		if e.Kind == "series" && e.Note == name {
			return false, nil
		}
	}
	if _, err := recordSeries(log, name, "warmup", c); err != nil {
		return false, err
	}
	return true, nil
}

func CurrentSeries(entries []shutdowntrial.Entry) string {
	name := ""
	for _, e := range entries {
		if e.Kind == "series" {
			name = e.Note
		}
	}
	return name
}

func SeriesEntries(entries []shutdowntrial.Entry) []shutdowntrial.Entry {
	for i := len(entries) - 1; i >= 0; i-- {
		if entries[i].Kind == "series" {
			return entries[i+1:]
		}
	}
	return nil
}

func exists(env Env, path string) bool {
	_, err := env.ReadFile(path)
	return err == nil
}

func IsPowerOff(jobs string) bool {
	return strings.Contains(jobs, "poweroff.target")
}

func ChooseArm(entries []shutdowntrial.Entry, rnd func(int) int) string {
	var normal, unload int
	for _, e := range entries {
		if e.Kind != "boot" || e.Resolves == "" {
			continue
		}
		switch e.Arm {
		case ArmNormal:
			normal++
		case ArmUnload:
			unload++
		}
	}
	switch {
	case normal < unload:
		return ArmNormal
	case unload < normal:
		return ArmUnload
	case rnd(2) == 0:
		return ArmNormal
	default:
		return ArmUnload
	}
}

func chainLength(entries []shutdowntrial.Entry) int {
	n := 0
	for i := len(entries) - 1; i >= 0; i-- {
		e := entries[i]
		if e.Kind != "boot" {
			continue
		}
		if e.Reason != "alarm" && e.Reason != "wol" && e.Reason != "wol-cal" {
			break
		}
		n++
	}
	return n
}

func Sessions(env Env) int {
	paths, err := env.Glob(SessionsGlob)
	if err != nil {
		return 0
	}
	n := 0
	for _, p := range paths {
		if strings.HasSuffix(p, ".ref") {
			continue
		}
		if data, err := env.ReadFile(p); err == nil && !countsAsLogin(string(data)) {
			continue
		}
		n++
	}
	return n
}

func countsAsLogin(session string) bool {
	for _, line := range strings.Split(session, "\n") {
		if class, ok := strings.CutPrefix(line, "CLASS="); ok {
			return !strings.HasPrefix(class, "manager") && !strings.HasPrefix(class, "background")
		}
	}
	return true
}

func nvidiaLoaded(modules string) string {
	for _, line := range strings.Split(modules, "\n") {
		if strings.HasPrefix(line, "nvidia") {
			return strings.Fields(line)[0]
		}
	}
	return ""
}

func unload(env Env) error {
	if err := env.Run("modprobe", "-r", "nvidia_drm", "nvidia_uvm", "nvidia_modeset", "nvidia"); err != nil {
		return fmt.Errorf("modprobe -r: %w", err)
	}
	env.Sleep(unloadSettle)
	data, err := env.ReadFile(ModulesPath)
	if err != nil {
		return err
	}
	if m := nvidiaLoaded(string(data)); m != "" {
		return fmt.Errorf("%s loaded again after unload", m)
	}
	return nil
}

func armAlarm(env Env, at time.Time) (int64, error) {
	unix := at.Unix()
	if err := env.WriteFile(AlarmPath, []byte("0")); err != nil {
		return 0, err
	}
	want := strconv.FormatInt(unix, 10)
	if err := env.WriteFile(AlarmPath, []byte(want)); err != nil {
		return 0, err
	}
	data, err := env.ReadFile(AlarmPath)
	if err != nil {
		return 0, err
	}
	if strings.TrimSpace(string(data)) != want {
		return 0, fmt.Errorf("alarm reads %q, want %s", strings.TrimSpace(string(data)), want)
	}
	return unix, nil
}

func Snapshot(env Env) map[string]string {
	m := map[string]string{}
	put := func(key, path string) {
		if b, err := env.ReadFile(path); err == nil {
			m[key] = strings.TrimSpace(string(b))
		}
	}
	if b, err := env.ReadFile(UptimePath); err == nil {
		if f := strings.Fields(string(b)); len(f) > 0 {
			m["uptime_s"] = f[0]
		}
	}
	put("gpu_power_state", gpuPCI+"/power_state")
	put("gpu_runtime_status", gpuPCI+"/power/runtime_status")
	put("loadavg", "/proc/loadavg")
	if paths, _ := env.Glob("/sys/class/power_supply/A*/online"); len(paths) > 0 {
		put("ac_online", paths[0])
	}
	var hottest int
	zones, _ := env.Glob("/sys/class/thermal/thermal_zone*/temp")
	for _, z := range zones {
		if b, err := env.ReadFile(z); err == nil {
			if v, err := strconv.Atoi(strings.TrimSpace(string(b))); err == nil && v > hottest {
				hottest = v
			}
		}
	}
	if hottest > 0 {
		m["temp_max_mc"] = strconv.Itoa(hottest)
	}
	if b, err := env.ReadFile(ModulesPath); err == nil {
		m["nvidia_loaded"] = strconv.FormatBool(nvidiaLoaded(string(b)) != "")
	}
	m["sessions"] = strconv.Itoa(Sessions(env))
	return m
}

func Begin(env Env, log *shutdowntrial.Log, c Ctx, breadcrumb func(string)) error {
	if exists(env, PausePath) {
		return nil
	}
	jobs, err := env.Output("systemctl", "list-jobs", "--no-legend")
	if err != nil || !IsPowerOff(jobs) {
		return nil
	}
	e := shutdowntrial.Entry{Kind: "begin", Time: c.Now, BootID: c.BootID, Kernel: c.Kernel, Trial: "campaign", State: Snapshot(env)}
	if err := log.Append(e); err != nil {
		return fmt.Errorf("record begin: %w", err)
	}
	breadcrumb(fmt.Sprintf("test-shutdown: campaign begin boot=%s", c.BootID))
	return nil
}

func Shutdown(env Env, log *shutdowntrial.Log, c Ctx, breadcrumb func(string)) error {
	if exists(env, PausePath) {
		return nil
	}
	jobs, err := env.Output("systemctl", "list-jobs", "--no-legend")
	if err != nil || !IsPowerOff(jobs) {
		return nil
	}
	entries, err := log.Read()
	if err != nil {
		return fmt.Errorf("read history: %w", err)
	}
	entry := shutdowntrial.Entry{Kind: "arm", Time: c.Now, BootID: c.BootID, Kernel: c.Kernel, Trial: "campaign", Arm: ArmNone}
	var errs []string
	chain := chainLength(entries)
	if CurrentSeries(entries) != "" {
		if c.RelayAddr != "" && chain <= MaxChain {
			if wake, err := requestWake(env, c, AlarmDelay); err != nil {
				errs = append(errs, "relay: "+err.Error())
			} else {
				entry.Arm = ArmWol
				if chain > 0 {
					entry.Arm = ArmWolShort
				}
				entry.AlarmUnix = wake
			}
		}
		if err := env.WriteFile(AlarmPath, []byte("0")); err != nil {
			errs = append(errs, "alarm: "+err.Error())
		}
	} else {
		armed := false
		if chain == 0 && c.RelayAddr != "" && wolDue(entries) {
			if wake, err := requestWake(env, c, AlarmDelay); err != nil {
				errs = append(errs, "relay: "+err.Error())
			} else {
				entry.Arm, entry.AlarmUnix, armed = ArmWol, wake, true
				if err := env.WriteFile(AlarmPath, []byte("0")); err != nil {
					errs = append(errs, "alarm: "+err.Error())
				}
			}
		}
		if !armed && chain < MaxChain {
			entry.Arm = ChooseArm(entries, c.Rand)
			if entry.Arm == ArmUnload {
				if err := unload(env); err != nil {
					entry.Arm = ArmInvalid
					errs = append(errs, err.Error())
				}
			}
			if unix, err := armAlarm(env, c.Now.Add(AlarmDelay)); err != nil {
				errs = append(errs, "alarm: "+err.Error())
			} else {
				entry.AlarmUnix = unix
			}
			if chain >= 1 && c.RelayAddr != "" && !wolProven(entries) {
				if wake, err := requestWake(env, c, CalDelay); err != nil {
					errs = append(errs, "calibration: "+err.Error())
				} else {
					entry.WolUnix = wake
				}
			}
		}
	}
	entry.State = Snapshot(env)
	entry.Error = strings.Join(errs, "; ")
	if err := log.Append(entry); err != nil {
		return fmt.Errorf("record arm: %w", err)
	}
	breadcrumb(fmt.Sprintf("test-shutdown: campaign arm=%s alarm=%d boot=%s", entry.Arm, entry.AlarmUnix, c.BootID))
	return nil
}

func wolDue(entries []shutdowntrial.Entry) bool {
	unattended := map[string]bool{}
	marks := map[string]string{}
	for _, e := range entries {
		switch e.Kind {
		case "boot":
			unattended[e.BootID] = e.Reason == "alarm" || e.Reason == "wol" || e.Reason == "wol-cal"
		case "mark":
			marks[e.Resolves] = e.Outcome
		}
	}
	var wol, normal int
	for _, e := range entries {
		if e.Kind != "boot" || e.Resolves == "" || unattended[e.Resolves] {
			continue
		}
		outcome := e.Outcome
		if m, ok := marks[e.Resolves]; ok {
			outcome = m
		}
		if outcome != "off" && outcome != "hung_or_unwoken" {
			continue
		}
		switch e.Arm {
		case ArmWol:
			wol++
		case ArmNormal:
			normal++
		}
	}
	return wol <= normal
}

func wolProven(entries []shutdowntrial.Entry) bool {
	for _, e := range entries {
		if e.Kind == "boot" && (e.Reason == "wol" || e.Reason == "wol-cal") {
			return true
		}
	}
	return false
}

func relayConfirmedWake(env Env, c Ctx, armBoot string) bool {
	if c.RelayAddr == "" {
		return false
	}
	var reply string
	var err error
	for try := 0; try < RelayTries; try++ {
		if try > 0 {
			env.Sleep(RelayRetryWait)
		}
		if reply, err = env.Exchange(c.RelayAddr, "STATUS "+armBoot, RelayTimeout); err == nil {
			break
		}
	}
	if err != nil {
		return false
	}
	f := strings.Fields(reply)
	return len(f) >= 2 && f[0] == "SENT" && f[1] == armBoot
}

func requestWake(env Env, c Ctx, delay time.Duration) (int64, error) {
	msg := fmt.Sprintf("ARM %s %d", c.BootID, int(delay.Seconds()))
	reply, err := env.Exchange(c.RelayAddr, msg, RelayTimeout)
	if err != nil {
		return 0, err
	}
	f := strings.Fields(reply)
	if len(f) != 3 || f[0] != "ACK" || f[1] != c.BootID {
		return 0, fmt.Errorf("unexpected reply %q", reply)
	}
	return strconv.ParseInt(f[2], 10, 64)
}

func lastUnresolvedArm(entries []shutdowntrial.Entry) *shutdowntrial.Entry {
	for i := len(entries) - 1; i >= 0; i-- {
		if entries[i].Kind != "arm" && entries[i].Kind != "begin" {
			continue
		}
		for _, later := range entries[i+1:] {
			if later.Kind == "boot" && later.Resolves == entries[i].BootID {
				return nil
			}
		}
		return &entries[i]
	}
	return nil
}

func warmupPending(entries []shutdowntrial.Entry) bool {
	si := -1
	for i := len(entries) - 1; i >= 0; i-- {
		if entries[i].Kind == "series" {
			si = i
			break
		}
	}
	if si < 0 || entries[si].Reason != "warmup" {
		return false
	}
	for _, later := range entries[si+1:] {
		if later.Kind == "boot" && later.Resolves != "" {
			return false
		}
	}
	return true
}

func Boot(env Env, log *shutdowntrial.Log, c Ctx) (shutdowntrial.Entry, error) {
	if exists(env, PausePath) {
		return shutdowntrial.Entry{}, nil
	}
	entries, err := log.Read()
	if err != nil {
		return shutdowntrial.Entry{}, fmt.Errorf("read history: %w", err)
	}
	for _, prev := range entries {
		if prev.Kind == "boot" && prev.BootID == c.BootID {
			return shutdowntrial.Entry{}, nil
		}
	}
	e := shutdowntrial.Entry{Kind: "boot", Time: c.Now, BootID: c.BootID, Kernel: c.Kernel, Trial: "campaign", Reason: "cold"}
	if p := lastUnresolvedArm(entries); p != nil {
		e.Resolves, e.Arm = p.BootID, p.Arm
		switch {
		case p.Kind == "begin":
			e.Outcome = "hung_early"
		case p.AlarmUnix == 0:
			e.Outcome = "unmeasured"
		case p.WolUnix != 0 && inWindow(env, c.Now, p.WolUnix):
			e.Reason, e.Outcome = "wol-cal", "off"
		case inWindow(env, c.Now, p.AlarmUnix):
			e.Reason, e.Outcome = "alarm", "off"
			if p.Arm == ArmWol || p.Arm == ArmWolShort {
				e.Reason = "wol"
			}
		case (p.Arm == ArmWol || p.Arm == ArmWolShort) && !relayConfirmedWake(env, c, p.BootID):
			e.Outcome = "unmeasured"
		default:
			e.Outcome = "hung_or_unwoken"
		}
		if p.Kind == "arm" && warmupPending(entries) {
			e.Outcome = "unmeasured"
		}
	}
	return e, log.Append(e)
}

func inWindow(env Env, now time.Time, alarmUnix int64) bool {
	b, err := env.ReadFile(UptimePath)
	if err != nil {
		return false
	}
	f := strings.Fields(string(b))
	if len(f) == 0 {
		return false
	}
	up, err := strconv.ParseFloat(f[0], 64)
	if err != nil {
		return false
	}
	kernelStart := now.Add(-time.Duration(up * float64(time.Second)))
	alarm := time.Unix(alarmUnix, 0)
	return !kernelStart.Before(alarm.Add(-WakeEarly)) && !kernelStart.After(alarm.Add(WakeLate))
}

func AutoCycle(env Env, log *shutdowntrial.Log, c Ctx, breadcrumb func(string)) error {
	if exists(env, PausePath) {
		return nil
	}
	entries, err := log.Read()
	if err != nil {
		return err
	}
	if len(entries) == 0 {
		return nil
	}
	last := entries[len(entries)-1]
	if last.Kind != "boot" || last.BootID != c.BootID || (last.Reason != "alarm" && last.Reason != "wol" && last.Reason != "wol-cal") {
		return nil
	}
	for waited := time.Duration(0); waited < CycleGrace; waited += CyclePoll {
		if Sessions(env) > 0 || exists(env, PausePath) {
			return nil
		}
		env.Sleep(CyclePoll)
	}
	if Sessions(env) > 0 || exists(env, PausePath) {
		return nil
	}
	breadcrumb(fmt.Sprintf("test-shutdown: campaign auto-cycle boot=%s", c.BootID))
	return env.Run("systemctl", "poweroff")
}

type ArmStats struct {
	N   int
	Off int
}

type Result struct {
	Normal      ArmStats
	Unload      ArmStats
	Wol         ArmStats
	WolShort    ArmStats
	AlarmWakes  int
	WolWakes    int
	CalWakes    int
	Invalid     int
	Unmeasured  int
	Early       int
	P           float64
	Verdict     string
	PWake       float64
	WakeVerdict string
}

func Mark(log *shutdowntrial.Log, outcome, note, target string, c Ctx) (shutdowntrial.Entry, error) {
	switch outcome {
	case "hung":
		outcome = "hung_or_unwoken"
	case "unknown":
		outcome = "unmeasured"
	case "off":
	default:
		return shutdowntrial.Entry{}, fmt.Errorf("outcome must be off, hung or unknown, got %q", outcome)
	}
	if target != "" && len(target) < 4 {
		return shutdowntrial.Entry{}, fmt.Errorf("target %q is too short to identify a shutdown", target)
	}
	entries, err := log.Read()
	if err != nil {
		return shutdowntrial.Entry{}, err
	}
	var found string
	for i := len(entries) - 1; i >= 0; i-- {
		e := entries[i]
		if e.Kind != "boot" || e.Resolves == "" {
			continue
		}
		if target == "" {
			found = e.Resolves
			break
		}
		if strings.HasPrefix(e.Resolves, target) {
			if found != "" && found != e.Resolves {
				return shutdowntrial.Entry{}, fmt.Errorf("target %q matches more than one shutdown", target)
			}
			found = e.Resolves
		}
	}
	if found == "" {
		return shutdowntrial.Entry{}, errors.New("no matching measured shutdown to mark")
	}
	m := shutdowntrial.Entry{Kind: "mark", Time: c.Now, BootID: c.BootID, Kernel: c.Kernel, Trial: "campaign",
		Resolves: found, Outcome: outcome, Note: note}
	return m, log.Append(m)
}

func Summarize(entries []shutdowntrial.Entry) Result {
	var r Result
	marks := map[string]string{}
	for _, e := range entries {
		if e.Kind == "mark" {
			marks[e.Resolves] = e.Outcome
		}
	}
	for _, e := range entries {
		if e.Kind != "boot" {
			continue
		}
		if m, ok := marks[e.Resolves]; ok && e.Resolves != "" {
			e.Outcome = m
		}
		switch e.Reason {
		case "alarm":
			r.AlarmWakes++
		case "wol":
			r.WolWakes++
		case "wol-cal":
			r.WolWakes++
			r.CalWakes++
		}
		if e.Resolves == "" {
			continue
		}
		if e.Outcome == "hung_early" {
			r.Early++
			continue
		}
		var st *ArmStats
		switch e.Arm {
		case ArmNormal:
			st = &r.Normal
		case ArmUnload:
			st = &r.Unload
		case ArmWol:
			st = &r.Wol
		case ArmWolShort:
			st = &r.WolShort
		case ArmInvalid:
			r.Invalid++
			continue
		default:
			r.Unmeasured++
			continue
		}
		if e.Outcome == "unmeasured" {
			r.Unmeasured++
			continue
		}
		st.N++
		if e.Outcome == "off" {
			st.Off++
		}
	}
	r.P = fisher(r.Normal.Off, r.Normal.N-r.Normal.Off, r.Unload.Off, r.Unload.N-r.Unload.Off)
	switch {
	case r.Normal.N < MinSamples || r.Unload.N < MinSamples:
		r.Verdict = fmt.Sprintf("need at least %d measured shutdowns per arm (normal %d, unload %d)", MinSamples, r.Normal.N, r.Unload.N)
	case r.AlarmWakes == 0 && r.CalWakes == 0:
		r.Verdict = "the RTC alarm never woke the machine: a cold boot may also mean it powered off, so these results are unreliable"
	case r.P < 0.05:
		r.Verdict = fmt.Sprintf("unload differs from normal (p=%.3f)", r.P)
	default:
		r.Verdict = fmt.Sprintf("no significant difference yet (p=%.3f)", r.P)
	}
	r.PWake = fisher(r.Normal.Off, r.Normal.N-r.Normal.Off, r.Wol.Off, r.Wol.N-r.Wol.Off)
	switch {
	case r.Wol.N == 0:
		r.WakeVerdict = "no shutdown measured with Wake-on-LAN yet"
	case r.WolWakes == 0:
		r.WakeVerdict = "Wake-on-LAN never woke rog: the no-alarm results are unreliable (WoL from S5 may not work, or the relay is down)"
	case r.Normal.N < MinSamples || r.Wol.N < MinSamples:
		r.WakeVerdict = fmt.Sprintf("need at least %d measured shutdowns per group to compare alarm and no-alarm (alarm %d, no-alarm %d)", MinSamples, r.Normal.N, r.Wol.N)
	case r.PWake < 0.05:
		r.WakeVerdict = fmt.Sprintf("no-alarm shutdowns differ from alarm-armed ones (p=%.3f)", r.PWake)
	default:
		r.WakeVerdict = fmt.Sprintf("no-alarm shutdowns do not differ from alarm-armed ones yet (p=%.3f)", r.PWake)
	}
	return r
}

func logChoose(n, k int) float64 {
	a, _ := math.Lgamma(float64(n + 1))
	b, _ := math.Lgamma(float64(k + 1))
	c, _ := math.Lgamma(float64(n - k + 1))
	return a - b - c
}

func fisher(a, b, c, d int) float64 {
	n1, n2, k := a+b, c+d, a+c
	total := n1 + n2
	if total == 0 {
		return 1
	}
	prob := func(x int) float64 {
		return math.Exp(logChoose(k, x) + logChoose(total-k, n1-x) - logChoose(total, n1))
	}
	observed := prob(a)
	var p float64
	for x := max(0, k-n2); x <= min(k, n1); x++ {
		if v := prob(x); v <= observed*(1+1e-9) {
			p += v
		}
	}
	return math.Min(p, 1)
}

const (
	CodeDriver             = "driver-loaded"
	CodeUnloadWorse        = "unload-worse"
	CodeAlarmMasks         = "alarm-masks-hang"
	CodeWolBetter          = "no-alarm-better"
	CodeNotSeparated       = "not-separated"
	CodeAlarmUnreliable    = "alarm-unreliable"
	CodeWolUnreliable      = "wol-unreliable"
	CodeSeriesOff          = "series-off"
	CodeUptime             = "uptime-matters"
	CodeShortWorse         = "short-uptime-worse"
	CodeUptimeNotSeparated = "uptime-not-separated"
)

type Diagnosis struct {
	Conclusive bool
	Code       string
	Text       string
}

func rate(g ArmStats) float64 {
	if g.N == 0 {
		return 0
	}
	return float64(g.Off) / float64(g.N)
}

func counts(r Result) string {
	return fmt.Sprintf("normal %d/%d off, unload %d/%d off, no-alarm wol %d/%d off, alarm wakes %d, wol wakes %d",
		r.Normal.Off, r.Normal.N, r.Unload.Off, r.Unload.N, r.Wol.Off, r.Wol.N, r.AlarmWakes, r.WolWakes)
}

func Diagnose(r Result) Diagnosis {
	switch {
	case r.AlarmWakes == 0 && r.CalWakes == 0 && r.Normal.N+r.Unload.N >= 3:
		return Diagnosis{true, CodeAlarmUnreliable, "The RTC alarm never woke the machine, so no shutdown can be classified. " +
			"Next: check the BIOS RTC wake setting or use another wake source."}
	case r.Wol.N >= 3 && r.WolWakes == 0:
		return Diagnosis{true, CodeWolUnreliable, "Wake-on-LAN never woke the machine, so no-alarm shutdowns cannot be classified. " +
			"Next: check that the relay host was up and the BIOS allows power-on by LAN, or run the relay on another host."}
	}
	if r.Normal.N >= MinSamples && r.Unload.N >= MinSamples {
		if p := fisher(r.Normal.Off, r.Normal.N-r.Normal.Off, r.Unload.Off, r.Unload.N-r.Unload.Off); p < 0.05 {
			if rate(r.Unload) > rate(r.Normal) {
				return Diagnosis{true, CodeDriver, fmt.Sprintf("The NVIDIA driver being loaded at poweroff causes the hang: "+
					"unloading the nvidia modules first powers off more often (p=%.3f; %s). "+
					"Next: unload the driver in a declarative shutdown unit (stop GPU consumers, modprobe -r) and confirm with consecutive powered-off shutdowns.", p, counts(r))}
			}
			return Diagnosis{true, CodeUnloadWorse, fmt.Sprintf("Unloading the nvidia modules before poweroff makes shutdowns worse (p=%.3f; %s). "+
				"Next: stop unloading and look at the firmware side.", p, counts(r))}
		}
	}
	if r.Normal.N >= MinSamples && r.Wol.N >= MinSamples && r.WolWakes >= 1 {
		if p := fisher(r.Normal.Off, r.Normal.N-r.Normal.Off, r.Wol.Off, r.Wol.N-r.Wol.Off); p < 0.05 {
			if rate(r.Wol) < rate(r.Normal) {
				return Diagnosis{true, CodeAlarmMasks, fmt.Sprintf("An armed RTC alarm changes the outcome: shutdowns without it hang while alarm-armed ones power off (p=%.3f; %s). "+
					"Next: arm a wake alarm before every poweroff as a workaround, and investigate the firmware S5 path without a wake source.", p, counts(r))}
			}
			return Diagnosis{true, CodeWolBetter, fmt.Sprintf("Shutdowns without an alarm power off more often than alarm-armed ones (p=%.3f; %s). "+
				"Next: treat the alarm as a risk factor and drop it from the procedure.", p, counts(r))}
		}
	}
	if r.Normal.N >= MinSamples && r.Unload.N >= MinSamples && r.Wol.N >= MinSamples {
		return Diagnosis{true, CodeNotSeparated, fmt.Sprintf("Neither unloading NVIDIA nor the RTC alarm separates the outcome (%s). "+
			"Next: look at the firmware or embedded controller side.", counts(r))}
	}
	return Diagnosis{}
}

func seriesCounts(r Result) string {
	return fmt.Sprintf("long %d/%d off, short %d/%d off, wol wakes %d",
		r.Wol.Off, r.Wol.N, r.WolShort.Off, r.WolShort.N, r.WolWakes)
}

func DiagnoseSeries(r Result) Diagnosis {
	switch {
	case r.Wol.N+r.WolShort.N >= 3 && r.WolWakes == 0:
		return Diagnosis{true, CodeWolUnreliable, "Wake-on-LAN never woke the machine, so no shutdown in this series can be classified. " +
			"Next: check that the relay host was up and the BIOS allows power-on by LAN, or run the relay on another host."}
	}
	if r.Wol.N < MinSamples || r.WolShort.N < MinSamples {
		return Diagnosis{}
	}
	if r.Wol.Off == r.Wol.N && r.WolShort.Off == r.WolShort.N {
		return Diagnosis{true, CodeSeriesOff, fmt.Sprintf("Every shutdown in the series powered off, so the poweroff path is not what fails (%s). "+
			"Next: confirm three consecutive unattended nights (T5).", seriesCounts(r))}
	}
	p := fisher(r.WolShort.Off, r.WolShort.N-r.WolShort.Off, r.Wol.Off, r.Wol.N-r.Wol.Off)
	if p < 0.05 {
		if rate(r.WolShort) > rate(r.Wol) {
			return Diagnosis{true, CodeUptime, fmt.Sprintf("Shutdowns with a short uptime power off more often than the ones with a long uptime (p=%.3f; %s). "+
				"Next: find what a long session leaves behind: services, USB devices, thermal/fan state; workaround: reboot before powering off.", p, seriesCounts(r))}
		}
		return Diagnosis{true, CodeShortWorse, fmt.Sprintf("Shutdowns with a short uptime power off less often than the ones with a long uptime (p=%.3f; %s). "+
			"Next: compare the state an unattended cycle leaves behind with the one of a long session, and repeat the series.", p, seriesCounts(r))}
	}
	return Diagnosis{true, CodeUptimeNotSeparated, fmt.Sprintf("The uptime does not separate the outcome (p=%.3f; %s). "+
		"Next: power off outside NixOS after a long session, phase 3.", p, seriesCounts(r))}
}

func Report(env Env, log *shutdowntrial.Log, c Ctx, breadcrumb func(string)) (string, error) {
	entries, err := log.Read()
	if err != nil {
		return "", err
	}
	name := CurrentSeries(entries)
	var d Diagnosis
	if name != "" {
		d = DiagnoseSeries(Summarize(SeriesEntries(entries)))
	} else {
		d = Diagnose(Summarize(entries))
	}
	if !d.Conclusive {
		return "", nil
	}
	code, header := d.Code, "Poweroff campaign result"
	if name != "" {
		code, header = name+"/"+d.Code, "Poweroff campaign result (series "+name+")"
	}
	if prev, err := env.ReadFile(ReportedPath); err == nil && strings.TrimSpace(string(prev)) == code {
		return "", nil
	}
	text := fmt.Sprintf("%s (%s)\nCode: %s\n\n%s\n\nThe campaign was paused. Resume with: sudo test-shutdown campaign resume\n",
		header, c.Now.Format("2006-01-02 15:04"), code, d.Text)
	for _, w := range []struct{ path, data string }{{ReportPath, text}, {PausePath, ""}, {ReportedPath, code}} {
		if err := env.WriteFile(w.path, []byte(w.data)); err != nil {
			return "", fmt.Errorf("write %s: %w", w.path, err)
		}
	}
	breadcrumb("test-shutdown: campaign conclusive code=" + code)
	return text, nil
}

func Brief(entries []shutdowntrial.Entry, paused bool, conclusion string) string {
	if conclusion != "" {
		return "RESULT: " + conclusion + " (see REPORT.txt)"
	}
	if name := CurrentSeries(entries); name != "" {
		r := Summarize(SeriesEntries(entries))
		line := fmt.Sprintf("series %s · long %d/%d · short %d/%d off", name, r.Wol.Off, r.Wol.N, r.WolShort.Off, r.WolShort.N)
		if paused {
			return "campaign paused · " + line
		}
		return line
	}
	r := Summarize(entries)
	line := fmt.Sprintf("normal %d/%d · unload %d/%d · wol %d/%d off", r.Normal.Off, r.Normal.N, r.Unload.Off, r.Unload.N, r.Wol.Off, r.Wol.N)
	if paused {
		return "campaign paused · " + line
	}
	return line
}
