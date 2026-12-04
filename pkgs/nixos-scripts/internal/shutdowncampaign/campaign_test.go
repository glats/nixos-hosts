package shutdowncampaign

import (
	"errors"
	"math"
	"path/filepath"
	"reflect"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/glats/nixos-scripts/internal/shutdowntrial"
)

var t0 = time.Date(2026, 11, 11, 23, 0, 0, 0, time.UTC)

type fakeEnv struct {
	files    map[string]string
	globs    map[string][]string
	globSeq  map[string][][]string
	globCall map[string]int
	outputs  map[string]string
	ops      []string
	failRun  map[string]error
	sleeps   []time.Duration
	reply    string
	exchErr  error
	exchErrs []error
}

func newEnv() *fakeEnv {
	return &fakeEnv{
		files:    map[string]string{ModulesPath: "snd 1 0 - Live 0x0\n", UptimePath: "40.5 100.0\n"},
		globs:    map[string][]string{},
		globSeq:  map[string][][]string{},
		globCall: map[string]int{},
		outputs:  map[string]string{"systemctl list-jobs --no-legend": "1 poweroff.target start waiting\n"},
		failRun:  map[string]error{},
	}
}

func (f *fakeEnv) ReadFile(p string) ([]byte, error) {
	v, ok := f.files[p]
	if !ok {
		return nil, errors.New("missing " + p)
	}
	return []byte(v), nil
}

func (f *fakeEnv) WriteFile(p string, d []byte) error {
	f.ops = append(f.ops, "write "+p+"="+string(d))
	if p == AlarmPath && string(d) != "0" {
		f.files[AlarmPath] = string(d)
	}
	return nil
}

func (f *fakeEnv) Glob(pattern string) ([]string, error) {
	if seq, ok := f.globSeq[pattern]; ok {
		i := f.globCall[pattern]
		f.globCall[pattern]++
		if i >= len(seq) {
			i = len(seq) - 1
		}
		return seq[i], nil
	}
	return f.globs[pattern], nil
}

func (f *fakeEnv) Run(name string, args ...string) error {
	cmd := strings.Join(append([]string{name}, args...), " ")
	f.ops = append(f.ops, "run "+cmd)
	return f.failRun[cmd]
}

func (f *fakeEnv) Output(name string, args ...string) (string, error) {
	return f.outputs[strings.Join(append([]string{name}, args...), " ")], nil
}

func (f *fakeEnv) Sleep(d time.Duration) { f.sleeps = append(f.sleeps, d) }

func (f *fakeEnv) Exchange(addr, msg string, timeout time.Duration) (string, error) {
	f.ops = append(f.ops, "exchange "+addr+" "+msg)
	if len(f.exchErrs) > 0 {
		e := f.exchErrs[0]
		f.exchErrs = f.exchErrs[1:]
		if e != nil {
			return "", e
		}
		return f.reply, nil
	}
	return f.reply, f.exchErr
}

const unloadCmd = "run modprobe -r nvidia_drm nvidia_uvm nvidia_modeset nvidia"

func ctx(boot string, rnd int) Ctx {
	return Ctx{BootID: boot, Kernel: "6.18.62", Now: t0, Rand: func(int) int { return rnd }}
}

func newLog(t *testing.T) *shutdowntrial.Log {
	return &shutdowntrial.Log{Path: filepath.Join(t.TempDir(), "trials.jsonl")}
}

func armEntry(boot, arm string, alarm int64) shutdowntrial.Entry {
	return shutdowntrial.Entry{Kind: "arm", BootID: boot, Arm: arm, AlarmUnix: alarm}
}

func bootEntry(boot, reason, resolves, arm, outcome string) shutdowntrial.Entry {
	return shutdowntrial.Entry{Kind: "boot", BootID: boot, Reason: reason, Resolves: resolves, Arm: arm, Outcome: outcome}
}

func TestChooseArmPicksTheLessSampledArm(t *testing.T) {
	entries := []shutdowntrial.Entry{
		bootEntry("b1", "alarm", "a1", ArmNormal, "off"),
		bootEntry("b2", "alarm", "a2", ArmNormal, "off"),
		bootEntry("b3", "alarm", "a3", ArmUnload, "off"),
	}
	if got := ChooseArm(entries, func(int) int { return 0 }); got != ArmUnload {
		t.Fatalf("got %s, want %s", got, ArmUnload)
	}
}

func TestChooseArmTieUsesRandomness(t *testing.T) {
	if got := ChooseArm(nil, func(int) int { return 0 }); got != ArmNormal {
		t.Fatalf("rand 0: %s", got)
	}
	if got := ChooseArm(nil, func(int) int { return 1 }); got != ArmUnload {
		t.Fatalf("rand 1: %s", got)
	}
}

func TestChooseArmIgnoresInvalidAndUnmeasured(t *testing.T) {
	entries := []shutdowntrial.Entry{
		bootEntry("b1", "cold", "a1", ArmInvalid, "hung_or_unwoken"),
		bootEntry("b2", "cold", "a2", ArmNone, "unmeasured"),
	}
	if got := ChooseArm(entries, func(int) int { return 1 }); got != ArmUnload {
		t.Fatalf("got %s", got)
	}
}

func TestShutdownIgnoresReboot(t *testing.T) {
	env := newEnv()
	env.outputs["systemctl list-jobs --no-legend"] = "1 reboot.target start waiting\n"
	log := newLog(t)
	if err := Shutdown(env, log, ctx("b1", 0), func(string) {}); err != nil {
		t.Fatal(err)
	}
	if len(env.ops) != 0 {
		t.Fatalf("reboot acted: %v", env.ops)
	}
	if e, _ := log.Read(); len(e) != 0 {
		t.Fatalf("reboot logged: %+v", e)
	}
}

func TestShutdownDoesNothingWhenPaused(t *testing.T) {
	env := newEnv()
	env.files[PausePath] = ""
	log := newLog(t)
	if err := Shutdown(env, log, ctx("b1", 0), func(string) {}); err != nil {
		t.Fatal(err)
	}
	if len(env.ops) != 0 {
		t.Fatalf("paused acted: %v", env.ops)
	}
}

func TestShutdownNormalArmOnlyArmsTheAlarm(t *testing.T) {
	env := newEnv()
	log := newLog(t)
	var crumbs []string
	if err := Shutdown(env, log, ctx("b1", 0), func(m string) { crumbs = append(crumbs, m) }); err != nil {
		t.Fatal(err)
	}
	alarm := strconv.FormatInt(t0.Add(AlarmDelay).Unix(), 10)
	want := []string{"write " + AlarmPath + "=0", "write " + AlarmPath + "=" + alarm}
	if !reflect.DeepEqual(env.ops, want) {
		t.Fatalf("ops %v, want %v", env.ops, want)
	}
	entries, _ := log.Read()
	if len(entries) != 1 || entries[0].Kind != "arm" || entries[0].Arm != ArmNormal || entries[0].BootID != "b1" || entries[0].AlarmUnix != t0.Add(AlarmDelay).Unix() {
		t.Fatalf("entries %+v", entries)
	}
	if len(crumbs) != 1 || !strings.Contains(crumbs[0], "arm=normal") {
		t.Fatalf("crumbs %v", crumbs)
	}
}

func TestShutdownUnloadArmUnloadsBeforeTheAlarm(t *testing.T) {
	env := newEnv()
	log := newLog(t)
	if err := Shutdown(env, log, ctx("b1", 1), func(string) {}); err != nil {
		t.Fatal(err)
	}
	if len(env.ops) != 3 || env.ops[0] != unloadCmd || !strings.HasPrefix(env.ops[1], "write "+AlarmPath) {
		t.Fatalf("ops %v", env.ops)
	}
	entries, _ := log.Read()
	if entries[0].Arm != ArmUnload || entries[0].Error != "" {
		t.Fatalf("entry %+v", entries[0])
	}
}

func TestShutdownUnloadFailureMarksArmInvalidButKeepsAlarm(t *testing.T) {
	env := newEnv()
	env.failRun[strings.TrimPrefix(unloadCmd, "run ")] = errors.New("in use")
	log := newLog(t)
	if err := Shutdown(env, log, ctx("b1", 1), func(string) {}); err != nil {
		t.Fatal(err)
	}
	entries, _ := log.Read()
	if entries[0].Arm != ArmInvalid || !strings.Contains(entries[0].Error, "in use") || entries[0].AlarmUnix == 0 {
		t.Fatalf("entry %+v", entries[0])
	}
}

func TestShutdownUnloadStillLoadedMarksArmInvalid(t *testing.T) {
	env := newEnv()
	env.files[ModulesPath] = "nvidia 111 1 nvidia_uvm, Live 0x0\n"
	log := newLog(t)
	if err := Shutdown(env, log, ctx("b1", 1), func(string) {}); err != nil {
		t.Fatal(err)
	}
	entries, _ := log.Read()
	if entries[0].Arm != ArmInvalid || !strings.Contains(entries[0].Error, "nvidia") {
		t.Fatalf("entry %+v", entries[0])
	}
}

func TestShutdownEndsTheChainWithoutAlarm(t *testing.T) {
	env := newEnv()
	log := newLog(t)
	for _, e := range []shutdowntrial.Entry{
		bootEntry("b0", "cold", "", "", ""),
		armEntry("b0", ArmNormal, 1),
		bootEntry("b1", "alarm", "b0", ArmNormal, "off"),
		armEntry("b1", ArmUnload, 2),
		bootEntry("b2", "alarm", "b1", ArmUnload, "off"),
	} {
		if err := log.Append(e); err != nil {
			t.Fatal(err)
		}
	}
	if err := Shutdown(env, log, ctx("b2", 0), func(string) {}); err != nil {
		t.Fatal(err)
	}
	if len(env.ops) != 0 {
		t.Fatalf("final shutdown acted: %v", env.ops)
	}
	entries, _ := log.Read()
	last := entries[len(entries)-1]
	if last.Kind != "arm" || last.Arm != ArmNone || last.AlarmUnix != 0 {
		t.Fatalf("last %+v", last)
	}
}

func TestShutdownKeepsAlarmAfterOneAutoCycle(t *testing.T) {
	env := newEnv()
	log := newLog(t)
	for _, e := range []shutdowntrial.Entry{
		bootEntry("b0", "cold", "", "", ""),
		armEntry("b0", ArmNormal, 1),
		bootEntry("b1", "alarm", "b0", ArmNormal, "off"),
	} {
		_ = log.Append(e)
	}
	if err := Shutdown(env, log, ctx("b1", 0), func(string) {}); err != nil {
		t.Fatal(err)
	}
	entries, _ := log.Read()
	if entries[len(entries)-1].AlarmUnix == 0 {
		t.Fatalf("alarm dropped too early: %+v", entries[len(entries)-1])
	}
}

func pending(alarm int64) []shutdowntrial.Entry {
	return []shutdowntrial.Entry{armEntry("b0", ArmUnload, alarm)}
}

func seed(t *testing.T, es []shutdowntrial.Entry) *shutdowntrial.Log {
	log := newLog(t)
	for _, e := range es {
		if err := log.Append(e); err != nil {
			t.Fatal(err)
		}
	}
	return log
}

func TestBootInsideTheAlarmWindowIsAnAlarmWakeAndOff(t *testing.T) {
	alarm := t0.Add(-70 * time.Second).Unix()
	log := seed(t, pending(alarm))
	env := newEnv()
	e, err := Boot(env, log, ctx("b1", 0))
	if err != nil {
		t.Fatal(err)
	}
	if e.Reason != "alarm" || e.Outcome != "off" || e.Resolves != "b0" || e.Arm != ArmUnload {
		t.Fatalf("entry %+v", e)
	}
	if got, _ := log.Read(); len(got) != 2 || got[1].Kind != "boot" {
		t.Fatalf("log %+v", got)
	}
}

func TestBootLongAfterTheAlarmIsHungOrUnwoken(t *testing.T) {
	alarm := t0.Add(-3 * time.Hour).Unix()
	log := seed(t, pending(alarm))
	e, err := Boot(newEnv(), log, ctx("b1", 0))
	if err != nil {
		t.Fatal(err)
	}
	if e.Reason != "cold" || e.Outcome != "hung_or_unwoken" {
		t.Fatalf("entry %+v", e)
	}
}

func TestBootAfterAnUnmeasuredArmIsUnmeasured(t *testing.T) {
	log := seed(t, pending(0))
	e, _ := Boot(newEnv(), log, ctx("b1", 0))
	if e.Outcome != "unmeasured" || e.Reason != "cold" {
		t.Fatalf("entry %+v", e)
	}
}

func TestBootWithoutPendingArmRecordsAColdBootOnly(t *testing.T) {
	log := newLog(t)
	e, _ := Boot(newEnv(), log, ctx("b1", 0))
	if e.Kind != "boot" || e.Reason != "cold" || e.Resolves != "" || e.Outcome != "" {
		t.Fatalf("entry %+v", e)
	}
}

func TestBootDoesNotResolveTheSameArmTwice(t *testing.T) {
	log := seed(t, []shutdowntrial.Entry{
		armEntry("b0", ArmNormal, 5),
		bootEntry("b1", "cold", "b0", ArmNormal, "hung_or_unwoken"),
	})
	e, _ := Boot(newEnv(), log, ctx("b2", 0))
	if e.Resolves != "" {
		t.Fatalf("resolved twice: %+v", e)
	}
}

func TestBootDoesNothingWhenPaused(t *testing.T) {
	env := newEnv()
	env.files[PausePath] = ""
	log := seed(t, pending(1))
	if _, err := Boot(env, log, ctx("b1", 0)); err != nil {
		t.Fatal(err)
	}
	if got, _ := log.Read(); len(got) != 1 {
		t.Fatalf("paused boot logged: %+v", got)
	}
}

func alarmBoot() []shutdowntrial.Entry {
	return []shutdowntrial.Entry{armEntry("b0", ArmNormal, 1), bootEntry("b1", "alarm", "b0", ArmNormal, "off")}
}

func TestAutoCyclePowersOffWhenNobodyLogsIn(t *testing.T) {
	env := newEnv()
	if err := AutoCycle(env, seed(t, alarmBoot()), ctx("b1", 0), func(string) {}); err != nil {
		t.Fatal(err)
	}
	if last := env.ops[len(env.ops)-1]; last != "run systemctl poweroff" {
		t.Fatalf("ops %v", env.ops)
	}
	var total time.Duration
	for _, s := range env.sleeps {
		total += s
	}
	if total < CycleGrace {
		t.Fatalf("waited %v, want >= %v", total, CycleGrace)
	}
}

func TestAutoCycleStopsWhenASessionAppears(t *testing.T) {
	env := newEnv()
	env.files["/run/systemd/sessions/3"] = "USER=glats\nCLASS=user\n"
	env.globSeq[SessionsGlob] = [][]string{{}, {}, {"/run/systemd/sessions/3"}}
	if err := AutoCycle(env, seed(t, alarmBoot()), ctx("b1", 0), func(string) {}); err != nil {
		t.Fatal(err)
	}
	for _, op := range env.ops {
		if op == "run systemctl poweroff" {
			t.Fatalf("powered off with a session: %v", env.ops)
		}
	}
}

func TestAutoCycleIgnoresSessionRefFiles(t *testing.T) {
	env := newEnv()
	env.globs[SessionsGlob] = []string{"/run/systemd/sessions/3.ref"}
	if err := AutoCycle(env, seed(t, alarmBoot()), ctx("b1", 0), func(string) {}); err != nil {
		t.Fatal(err)
	}
	if env.ops[len(env.ops)-1] != "run systemctl poweroff" {
		t.Fatalf("ref file counted as session: %v", env.ops)
	}
}

func TestAutoCycleSkipsAColdBoot(t *testing.T) {
	env := newEnv()
	log := seed(t, []shutdowntrial.Entry{bootEntry("b1", "cold", "", "", "")})
	if err := AutoCycle(env, log, ctx("b1", 0), func(string) {}); err != nil {
		t.Fatal(err)
	}
	if len(env.ops) != 0 {
		t.Fatalf("cold boot cycled: %v", env.ops)
	}
}

func TestAutoCycleSkipsWhenPaused(t *testing.T) {
	env := newEnv()
	env.files[PausePath] = ""
	if err := AutoCycle(env, seed(t, alarmBoot()), ctx("b1", 0), func(string) {}); err != nil {
		t.Fatal(err)
	}
	if len(env.ops) != 0 {
		t.Fatalf("paused cycled: %v", env.ops)
	}
}

func TestSessionCountSkipsRefFiles(t *testing.T) {
	env := newEnv()
	env.files["/run/systemd/sessions/1"] = "CLASS=user\n"
	env.files["/run/systemd/sessions/c2"] = "CLASS=greeter\n"
	env.globs[SessionsGlob] = []string{"/run/systemd/sessions/1", "/run/systemd/sessions/1.ref", "/run/systemd/sessions/c2"}
	if got := Sessions(env); got != 2 {
		t.Fatalf("got %d", got)
	}
}

func TestSessionCountIgnoresLingerManagerAndBackgroundSessions(t *testing.T) {
	env := newEnv()
	env.files["/run/systemd/sessions/1"] = "USER=glats\nTYPE=unspecified\nCLASS=manager\n"
	env.files["/run/systemd/sessions/2"] = "CLASS=manager-early\n"
	env.files["/run/systemd/sessions/3"] = "CLASS=background\n"
	env.globs[SessionsGlob] = []string{"/run/systemd/sessions/1", "/run/systemd/sessions/2", "/run/systemd/sessions/3"}
	if got := Sessions(env); got != 0 {
		t.Fatalf("got %d, want 0", got)
	}
}

func TestSessionCountTreatsUnreadableSessionAsPresent(t *testing.T) {
	env := newEnv()
	env.globs[SessionsGlob] = []string{"/run/systemd/sessions/9"}
	if got := Sessions(env); got != 1 {
		t.Fatalf("got %d, want 1", got)
	}
}

func TestAutoCycleIgnoresTheLingerManagerSession(t *testing.T) {
	env := newEnv()
	env.files["/run/systemd/sessions/1"] = "CLASS=manager\n"
	env.globs[SessionsGlob] = []string{"/run/systemd/sessions/1"}
	if err := AutoCycle(env, seed(t, alarmBoot()), ctx("b1", 0), func(string) {}); err != nil {
		t.Fatal(err)
	}
	if env.ops[len(env.ops)-1] != "run systemctl poweroff" {
		t.Fatalf("manager session blocked the cycle: %v", env.ops)
	}
}

func TestSummarizeCountsMeasuredArmsAndAlarmWakes(t *testing.T) {
	var es []shutdowntrial.Entry
	for i := 0; i < 5; i++ {
		es = append(es, bootEntry("n"+strconv.Itoa(i), "cold", "x", ArmNormal, "hung_or_unwoken"))
		es = append(es, bootEntry("u"+strconv.Itoa(i), "alarm", "y", ArmUnload, "off"))
	}
	es = append(es, bootEntry("bad", "cold", "z", ArmInvalid, "hung_or_unwoken"))
	es = append(es, bootEntry("none", "cold", "w", ArmNone, "unmeasured"))
	s := Summarize(es)
	if s.Normal.N != 5 || s.Normal.Off != 0 || s.Unload.N != 5 || s.Unload.Off != 5 {
		t.Fatalf("summary %+v", s)
	}
	if s.AlarmWakes != 5 || s.Invalid != 1 || s.Unmeasured != 1 {
		t.Fatalf("summary %+v", s)
	}
	if math.Abs(s.P-2.0/252.0) > 1e-9 {
		t.Fatalf("p=%v want %v", s.P, 2.0/252.0)
	}
	if !strings.Contains(s.Verdict, "differs") {
		t.Fatalf("verdict %q", s.Verdict)
	}
}

func TestSummarizeWarnsWhenTheAlarmNeverWoke(t *testing.T) {
	var es []shutdowntrial.Entry
	for i := 0; i < 5; i++ {
		es = append(es, bootEntry("n"+strconv.Itoa(i), "cold", "x", ArmNormal, "hung_or_unwoken"))
		es = append(es, bootEntry("u"+strconv.Itoa(i), "cold", "y", ArmUnload, "hung_or_unwoken"))
	}
	if v := Summarize(es).Verdict; !strings.Contains(v, "alarm") {
		t.Fatalf("verdict %q", v)
	}
}

func TestSummarizeNeedsMoreSamples(t *testing.T) {
	es := []shutdowntrial.Entry{bootEntry("n", "alarm", "x", ArmNormal, "off")}
	if v := Summarize(es).Verdict; !strings.Contains(v, "need") {
		t.Fatalf("verdict %q", v)
	}
}

func TestBeginRecordsTheStartOfAPowerOff(t *testing.T) {
	env := newEnv()
	log := newLog(t)
	var crumbs []string
	if err := Begin(env, log, ctx("b1", 0), func(m string) { crumbs = append(crumbs, m) }); err != nil {
		t.Fatal(err)
	}
	if len(env.ops) != 0 {
		t.Fatalf("begin changed the system: %v", env.ops)
	}
	entries, _ := log.Read()
	if len(entries) != 1 || entries[0].Kind != "begin" || entries[0].BootID != "b1" || entries[0].State["uptime_s"] == "" {
		t.Fatalf("entries %+v", entries)
	}
	if len(crumbs) != 1 || !strings.Contains(crumbs[0], "campaign begin") {
		t.Fatalf("crumbs %v", crumbs)
	}
}

func TestBeginIgnoresRebootAndPause(t *testing.T) {
	env := newEnv()
	env.outputs["systemctl list-jobs --no-legend"] = "1 reboot.target start waiting\n"
	log := newLog(t)
	_ = Begin(env, log, ctx("b1", 0), func(string) {})
	env2 := newEnv()
	env2.files[PausePath] = ""
	_ = Begin(env2, log, ctx("b1", 0), func(string) {})
	if e, _ := log.Read(); len(e) != 0 {
		t.Fatalf("logged: %+v", e)
	}
}

func TestBootAfterBeginWithoutArmIsAnEarlyHang(t *testing.T) {
	log := seed(t, []shutdowntrial.Entry{{Kind: "begin", BootID: "b0"}})
	e, err := Boot(newEnv(), log, ctx("b1", 0))
	if err != nil {
		t.Fatal(err)
	}
	if e.Outcome != "hung_early" || e.Resolves != "b0" || e.Reason != "cold" || e.Arm != "" {
		t.Fatalf("entry %+v", e)
	}
}

func TestBootAfterBeginAndArmUsesTheArm(t *testing.T) {
	alarm := t0.Add(-70 * time.Second).Unix()
	log := seed(t, []shutdowntrial.Entry{{Kind: "begin", BootID: "b0"}, armEntry("b0", ArmNormal, alarm)})
	e, _ := Boot(newEnv(), log, ctx("b1", 0))
	if e.Outcome != "off" || e.Arm != ArmNormal {
		t.Fatalf("entry %+v", e)
	}
}

func TestSummarizeCountsEarlyHangs(t *testing.T) {
	es := []shutdowntrial.Entry{{Kind: "boot", BootID: "b1", Reason: "cold", Resolves: "b0", Outcome: "hung_early"}}
	if r := Summarize(es); r.Early != 1 || r.Normal.N != 0 || r.Unload.N != 0 {
		t.Fatalf("summary %+v", r)
	}
}

const relayAddr = "172.16.0.11:6667"

func relayCtx(boot string) Ctx {
	c := ctx(boot, 0)
	c.RelayAddr = relayAddr
	return c
}

func twoAlarmWakes() []shutdowntrial.Entry {
	return []shutdowntrial.Entry{
		bootEntry("b0", "cold", "", "", ""),
		armEntry("b0", ArmNormal, 1),
		bootEntry("b1", "alarm", "b0", ArmNormal, "off"),
		armEntry("b1", ArmUnload, 2),
		bootEntry("b2", "alarm", "b1", ArmUnload, "off"),
	}
}

func TestBootInsideTheWolWindowIsAWolWake(t *testing.T) {
	wake := t0.Add(-70 * time.Second).Unix()
	log := seed(t, []shutdowntrial.Entry{armEntry("b0", ArmWol, wake)})
	e, err := Boot(newEnv(), log, ctx("b1", 0))
	if err != nil {
		t.Fatal(err)
	}
	if e.Reason != "wol" || e.Outcome != "off" || e.Arm != ArmWol {
		t.Fatalf("entry %+v", e)
	}
}

func TestAutoCyclePowersOffAfterAWolWake(t *testing.T) {
	env := newEnv()
	log := seed(t, []shutdowntrial.Entry{armEntry("b0", ArmWol, 1), bootEntry("b1", "wol", "b0", ArmWol, "off")})
	if err := AutoCycle(env, log, ctx("b1", 0), func(string) {}); err != nil {
		t.Fatal(err)
	}
	if env.ops[len(env.ops)-1] != "run systemctl poweroff" {
		t.Fatalf("ops %v", env.ops)
	}
}

func TestSummarizeSeparatesWolMeasuredShutdownsAndWarnsWhenWolNeverWoke(t *testing.T) {
	es := []shutdowntrial.Entry{
		bootEntry("a", "alarm", "x", ArmNormal, "off"),
		bootEntry("b", "cold", "y", ArmWol, "hung_or_unwoken"),
	}
	r := Summarize(es)
	if r.Wol.N != 1 || r.Wol.Off != 0 || r.WolWakes != 0 {
		t.Fatalf("summary %+v", r)
	}
	if !strings.Contains(r.WakeVerdict, "never woke") {
		t.Fatalf("wake verdict %q", r.WakeVerdict)
	}
}

func TestSummarizeComparesAlarmAndWolWhenEnoughSamples(t *testing.T) {
	var es []shutdowntrial.Entry
	for i := 0; i < 5; i++ {
		es = append(es, bootEntry("n"+strconv.Itoa(i), "alarm", "x", ArmNormal, "off"))
		es = append(es, bootEntry("w"+strconv.Itoa(i), "cold", "y", ArmWol, "hung_or_unwoken"))
	}
	es = append(es, bootEntry("w9", "wol", "y", ArmWol, "off"))
	r := Summarize(es)
	if r.WolWakes != 1 || !strings.Contains(r.WakeVerdict, "differ") {
		t.Fatalf("summary %+v", r)
	}
}

func TestBootIsIdempotentWithinTheSameBoot(t *testing.T) {
	log := seed(t, []shutdowntrial.Entry{bootEntry("b1", "cold", "", "", "")})
	e, err := Boot(newEnv(), log, ctx("b1", 0))
	if err != nil {
		t.Fatal(err)
	}
	if e.Kind != "" {
		t.Fatalf("recorded again: %+v", e)
	}
	if got, _ := log.Read(); len(got) != 1 {
		t.Fatalf("log %+v", got)
	}
}

func humanShutdownEntries() []shutdowntrial.Entry {
	return []shutdowntrial.Entry{bootEntry("b0", "cold", "", "", "")}
}

func TestFirstShutdownOfAChainIsMeasuredWithWakeOnLan(t *testing.T) {
	env := newEnv()
	wake := t0.Add(AlarmDelay).Unix()
	env.reply = "ACK b0 " + strconv.FormatInt(wake, 10)
	log := seed(t, humanShutdownEntries())
	if err := Shutdown(env, log, relayCtx("b0"), func(string) {}); err != nil {
		t.Fatal(err)
	}
	want := []string{
		"exchange " + relayAddr + " ARM b0 " + strconv.Itoa(int(AlarmDelay.Seconds())),
		"write " + AlarmPath + "=0",
	}
	if !reflect.DeepEqual(env.ops, want) {
		t.Fatalf("ops %v, want %v", env.ops, want)
	}
	entries, _ := log.Read()
	last := entries[len(entries)-1]
	if last.Arm != ArmWol || last.AlarmUnix != wake || last.Error != "" {
		t.Fatalf("last %+v", last)
	}
}

func TestFirstShutdownFallsBackToTheAlarmWhenTheRelayIsDown(t *testing.T) {
	env := newEnv()
	env.exchErr = errors.New("timeout")
	log := seed(t, humanShutdownEntries())
	if err := Shutdown(env, log, relayCtx("b0"), func(string) {}); err != nil {
		t.Fatal(err)
	}
	entries, _ := log.Read()
	last := entries[len(entries)-1]
	if (last.Arm != ArmNormal && last.Arm != ArmUnload) || last.AlarmUnix == 0 || !strings.Contains(last.Error, "relay") {
		t.Fatalf("last %+v", last)
	}
}

func TestFirstShutdownFallsBackToTheAlarmOnAnUnexpectedReply(t *testing.T) {
	env := newEnv()
	env.reply = "NOPE"
	log := seed(t, humanShutdownEntries())
	_ = Shutdown(env, log, relayCtx("b0"), func(string) {})
	entries, _ := log.Read()
	if last := entries[len(entries)-1]; last.AlarmUnix == 0 || last.Error == "" || last.Arm == ArmWol {
		t.Fatalf("last %+v", last)
	}
}

func TestFirstShutdownUsesTheAlarmWhenWolIsAheadOfTheAlarmGroup(t *testing.T) {
	env := newEnv()
	log := seed(t, []shutdowntrial.Entry{
		bootEntry("w1", "wol", "x", ArmWol, "off"),
		bootEntry("w2", "wol", "y", ArmWol, "off"),
		bootEntry("n1", "alarm", "z", ArmNormal, "off"),
		bootEntry("b0", "cold", "", "", ""),
	})
	if err := Shutdown(env, log, relayCtx("b0"), func(string) {}); err != nil {
		t.Fatal(err)
	}
	for _, op := range env.ops {
		if strings.HasPrefix(op, "exchange") {
			t.Fatalf("wol used while ahead: %v", env.ops)
		}
	}
}

func TestLaterShutdownsOfAChainNeverUseWol(t *testing.T) {
	for name, es := range map[string][]shutdowntrial.Entry{
		"after one wake": {armEntry("b0", ArmWol, 1), bootEntry("b1", "wol", "b0", ArmWol, "off")},
		"after two wakes": append(twoAlarmWakes(),
			shutdowntrial.Entry{Kind: "arm", BootID: "b2", Arm: ArmNormal, AlarmUnix: 3}),
	} {
		env := newEnv()
		log := seed(t, es)
		_ = Shutdown(env, log, relayCtx("b9"), func(string) {})
		for _, op := range env.ops {
			if strings.HasPrefix(op, "exchange") {
				t.Fatalf("%s: wol used: %v", name, env.ops)
			}
		}
	}
}

func TestShutdownAfterAWolWakeContinuesWithTheAlarm(t *testing.T) {
	env := newEnv()
	log := seed(t, []shutdowntrial.Entry{armEntry("b0", ArmWol, 1), bootEntry("b1", "wol", "b0", ArmWol, "off")})
	if err := Shutdown(env, log, relayCtx("b1"), func(string) {}); err != nil {
		t.Fatal(err)
	}
	entries, _ := log.Read()
	if last := entries[len(entries)-1]; last.AlarmUnix == 0 || last.Arm == ArmNone {
		t.Fatalf("last %+v", last)
	}
}

func TestChainEndStaysPlainEvenWithARelay(t *testing.T) {
	env := newEnv()
	log := seed(t, twoAlarmWakes())
	if err := Shutdown(env, log, relayCtx("b2"), func(string) {}); err != nil {
		t.Fatal(err)
	}
	if len(env.ops) != 0 {
		t.Fatalf("acted: %v", env.ops)
	}
}

func group(n, off int) ArmStats { return ArmStats{N: n, Off: off} }

func TestDiagnoseNeedsMoreDataBelowTheThreshold(t *testing.T) {
	d := Diagnose(Result{Normal: group(3, 3), Unload: group(3, 3), AlarmWakes: 6})
	if d.Conclusive {
		t.Fatalf("concluded early: %+v", d)
	}
}

func TestDiagnoseBlamesTheDriverWhenUnloadFixesTheHang(t *testing.T) {
	r := Summarize(boots(ArmNormal, 5, 0, ArmUnload, 5, 5))
	d := Diagnose(r)
	if !d.Conclusive || d.Code != CodeDriver || !strings.Contains(d.Text, "unload") {
		t.Fatalf("diagnosis %+v", d)
	}
}

func TestDiagnoseFlagsUnloadMakingThingsWorse(t *testing.T) {
	d := Diagnose(Summarize(boots(ArmNormal, 5, 5, ArmUnload, 5, 0)))
	if !d.Conclusive || d.Code != CodeUnloadWorse {
		t.Fatalf("diagnosis %+v", d)
	}
}

func TestDiagnoseBlamesTheAlarmWhenOnlyAlarmArmedShutdownsPowerOff(t *testing.T) {
	r := Summarize(boots(ArmNormal, 5, 5, ArmWol, 5, 1))
	d := Diagnose(r)
	if !d.Conclusive || d.Code != CodeAlarmMasks {
		t.Fatalf("diagnosis %+v (summary %+v)", d, r)
	}
}

func TestDiagnoseReportsWhenNoFactorSeparatesTheOutcome(t *testing.T) {
	d := Diagnose(Summarize(boots(ArmNormal, 5, 4, ArmUnload, 5, 4, ArmWol, 5, 4)))
	if !d.Conclusive || d.Code != CodeNotSeparated {
		t.Fatalf("diagnosis %+v", d)
	}
}

func TestDiagnoseSaysTheAlarmCannotBeTrustedWhenItNeverWoke(t *testing.T) {
	d := Diagnose(Result{Normal: group(2, 0), Unload: group(2, 0), AlarmWakes: 0})
	if !d.Conclusive || d.Code != CodeAlarmUnreliable {
		t.Fatalf("diagnosis %+v", d)
	}
}

func TestDiagnoseSaysWolCannotBeTrustedWhenItNeverWoke(t *testing.T) {
	d := Diagnose(Result{Normal: group(3, 3), Wol: group(3, 0), AlarmWakes: 3, WolWakes: 0})
	if !d.Conclusive || d.Code != CodeWolUnreliable {
		t.Fatalf("diagnosis %+v", d)
	}
}

func boots(spec ...any) []shutdowntrial.Entry {
	var es []shutdowntrial.Entry
	for i := 0; i+2 < len(spec)+0 && i < len(spec); i += 3 {
		arm := spec[i].(string)
		n, off := spec[i+1].(int), spec[i+2].(int)
		for j := 0; j < n; j++ {
			reason, outcome := "cold", "hung_or_unwoken"
			if j < off {
				reason, outcome = "alarm", "off"
				if arm == ArmWol || arm == ArmWolShort {
					reason = "wol"
				}
			}
			es = append(es, bootEntry(arm+strconv.Itoa(j), reason, "r", arm, outcome))
		}
	}
	return es
}

func TestReportWritesTheDiagnosisPausesAndIsIdempotent(t *testing.T) {
	env := newEnv()
	log := seed(t, boots(ArmNormal, 5, 0, ArmUnload, 5, 5))
	text, err := Report(env, log, ctx("b1", 0), func(string) {})
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(text, "unload") {
		t.Fatalf("text %q", text)
	}
	var wrote []string
	for _, op := range env.ops {
		wrote = append(wrote, op)
	}
	joined := strings.Join(wrote, "\n")
	if !strings.Contains(joined, "write "+ReportPath+"=") || !strings.Contains(joined, "write "+PausePath+"=") {
		t.Fatalf("ops %v", env.ops)
	}
	env.files[ReportedPath] = CodeDriver
	env.ops = nil
	again, err := Report(env, log, ctx("b2", 0), func(string) {})
	if err != nil || again != "" || len(env.ops) != 0 {
		t.Fatalf("not idempotent: %q %v %v", again, err, env.ops)
	}
}

func TestReportStaysSilentWhenInconclusive(t *testing.T) {
	env := newEnv()
	log := seed(t, boots(ArmNormal, 2, 2))
	text, err := Report(env, log, ctx("b1", 0), func(string) {})
	if err != nil || text != "" || len(env.ops) != 0 {
		t.Fatalf("got %q %v %v", text, err, env.ops)
	}
}

func TestBriefIsOneShortLine(t *testing.T) {
	log := boots(ArmNormal, 4, 4, ArmUnload, 3, 3, ArmWol, 1, 1)
	line := Brief(log, false, "")
	if strings.Contains(line, "\n") || !strings.Contains(line, "4/4") || !strings.Contains(line, "3/3") || !strings.Contains(line, "1/1") {
		t.Fatalf("brief %q", line)
	}
	if len(line) > 60 {
		t.Fatalf("too long (%d): %q", len(line), line)
	}
}

func TestBriefShowsTheConclusionOrPause(t *testing.T) {
	if got := Brief(nil, true, ""); !strings.Contains(got, "paused") {
		t.Fatalf("paused brief %q", got)
	}
	if got := Brief(nil, false, CodeDriver); !strings.Contains(got, CodeDriver) {
		t.Fatalf("conclusion brief %q", got)
	}
}

func wolArmPending(wake int64) []shutdowntrial.Entry {
	return []shutdowntrial.Entry{armEntry("b0", ArmWol, wake)}
}

func TestBootConfirmsAWolHangWithTheRelay(t *testing.T) {
	env := newEnv()
	env.reply = "SENT b0 123"
	log := seed(t, wolArmPending(t0.Add(-3*time.Hour).Unix()))
	e, _ := Boot(env, log, relayCtx("b1"))
	if e.Outcome != "hung_or_unwoken" {
		t.Fatalf("entry %+v", e)
	}
	if len(env.ops) != 1 || env.ops[0] != "exchange "+relayAddr+" STATUS b0" {
		t.Fatalf("ops %v", env.ops)
	}
}

func TestBootDoesNotCallItAHangWhenTheRelayNeverSentTheWake(t *testing.T) {
	for name, setup := range map[string]func(*fakeEnv){
		"unknown":     func(e *fakeEnv) { e.reply = "UNKNOWN b0" },
		"pending":     func(e *fakeEnv) { e.reply = "PENDING b0 5" },
		"unreachable": func(e *fakeEnv) { e.exchErr = errors.New("timeout") },
	} {
		env := newEnv()
		setup(env)
		log := seed(t, wolArmPending(t0.Add(-3*time.Hour).Unix()))
		e, _ := Boot(env, log, relayCtx("b1"))
		if e.Outcome != "unmeasured" {
			t.Fatalf("%s: entry %+v", name, e)
		}
	}
}

func TestBootWithoutARelayLeavesAWolArmUnmeasured(t *testing.T) {
	log := seed(t, wolArmPending(t0.Add(-3*time.Hour).Unix()))
	e, _ := Boot(newEnv(), log, ctx("b1", 0))
	if e.Outcome != "unmeasured" {
		t.Fatalf("entry %+v", e)
	}
}

func TestAlarmArmsDoNotAskTheRelayWhenItIsNotConfigured(t *testing.T) {
	env := newEnv()
	log := seed(t, []shutdowntrial.Entry{armEntry("b0", ArmNormal, 1), bootEntry("b1", "alarm", "b0", ArmNormal, "off")})
	if err := Shutdown(env, log, ctx("b1", 0), func(string) {}); err != nil {
		t.Fatal(err)
	}
	for _, op := range env.ops {
		if strings.HasPrefix(op, "exchange") {
			t.Fatalf("asked a relay that is not configured: %v", env.ops)
		}
	}
}

func TestFirstAutoCycleCalibratesWolBeforeTheAlarm(t *testing.T) {
	env := newEnv()
	wake := t0.Add(CalDelay).Unix()
	env.reply = "ACK b1 " + strconv.FormatInt(wake, 10)
	log := seed(t, []shutdowntrial.Entry{armEntry("b0", ArmNormal, 1), bootEntry("b1", "alarm", "b0", ArmNormal, "off")})
	if err := Shutdown(env, log, relayCtx("b1"), func(string) {}); err != nil {
		t.Fatal(err)
	}
	found := false
	for _, op := range env.ops {
		if op == "exchange "+relayAddr+" ARM b1 "+strconv.Itoa(int(CalDelay.Seconds())) {
			found = true
		}
	}
	if !found {
		t.Fatalf("no calibration request: %v", env.ops)
	}
	entries, _ := log.Read()
	last := entries[len(entries)-1]
	if last.WolUnix != wake || last.AlarmUnix != t0.Add(AlarmDelay).Unix() || (last.Arm != ArmNormal && last.Arm != ArmUnload) {
		t.Fatalf("last %+v", last)
	}
}

func TestCalibrationStopsOnceWolIsProven(t *testing.T) {
	env := newEnv()
	log := seed(t, []shutdowntrial.Entry{
		armEntry("b0", ArmNormal, 1),
		bootEntry("b1", "wol-cal", "b0", ArmNormal, "off"),
	})
	if err := Shutdown(env, log, relayCtx("b1"), func(string) {}); err != nil {
		t.Fatal(err)
	}
	for _, op := range env.ops {
		if strings.HasPrefix(op, "exchange") {
			t.Fatalf("calibrated again after WoL was proven: %v", env.ops)
		}
	}
}

func TestCalibrationFailureStillArmsTheAlarm(t *testing.T) {
	env := newEnv()
	env.exchErr = errors.New("timeout")
	log := seed(t, []shutdowntrial.Entry{armEntry("b0", ArmNormal, 1), bootEntry("b1", "alarm", "b0", ArmNormal, "off")})
	_ = Shutdown(env, log, relayCtx("b1"), func(string) {})
	entries, _ := log.Read()
	if last := entries[len(entries)-1]; last.AlarmUnix == 0 || last.WolUnix != 0 {
		t.Fatalf("last %+v", last)
	}
}

func TestBootInsideTheCalibrationWindowIsAWolCalWake(t *testing.T) {
	wake := t0.Add(-70 * time.Second).Unix()
	e0 := armEntry("b0", ArmNormal, t0.Add(4*time.Minute).Unix())
	e0.WolUnix = wake
	log := seed(t, []shutdowntrial.Entry{e0})
	e, _ := Boot(newEnv(), log, ctx("b1", 0))
	if e.Reason != "wol-cal" || e.Outcome != "off" || e.Arm != ArmNormal {
		t.Fatalf("entry %+v", e)
	}
}

func TestAutoCycleContinuesAfterACalibrationWake(t *testing.T) {
	env := newEnv()
	log := seed(t, []shutdowntrial.Entry{armEntry("b0", ArmNormal, 1), bootEntry("b1", "wol-cal", "b0", ArmNormal, "off")})
	if err := AutoCycle(env, log, ctx("b1", 0), func(string) {}); err != nil {
		t.Fatal(err)
	}
	if env.ops[len(env.ops)-1] != "run systemctl poweroff" {
		t.Fatalf("ops %v", env.ops)
	}
}

func TestCalibrationWakesProveWolWithoutCountingAsAlarmWakes(t *testing.T) {
	es := []shutdowntrial.Entry{bootEntry("a", "wol-cal", "x", ArmNormal, "off")}
	r := Summarize(es)
	if r.WolWakes != 1 || r.AlarmWakes != 0 || r.CalWakes != 1 || r.Normal.N != 1 {
		t.Fatalf("summary %+v", r)
	}
	if d := Diagnose(Result{Normal: group(2, 2), Unload: group(2, 2), CalWakes: 1}); d.Code == CodeAlarmUnreliable {
		t.Fatalf("flagged the alarm as unreliable although only calibration woke the machine: %+v", d)
	}
}

func TestBootRetriesTheRelayWhileTheNetworkComesUp(t *testing.T) {
	env := newEnv()
	env.reply = "SENT b0 123"
	env.exchErrs = []error{errors.New("no route"), errors.New("no route"), nil}
	log := seed(t, wolArmPending(t0.Add(-3*time.Hour).Unix()))
	e, _ := Boot(env, log, relayCtx("b1"))
	if e.Outcome != "hung_or_unwoken" {
		t.Fatalf("entry %+v", e)
	}
	if len(env.sleeps) != 2 {
		t.Fatalf("sleeps %v", env.sleeps)
	}
}

func TestBootGivesUpOnTheRelayAfterBoundedRetries(t *testing.T) {
	env := newEnv()
	env.exchErr = errors.New("no route")
	log := seed(t, wolArmPending(t0.Add(-3*time.Hour).Unix()))
	e, _ := Boot(env, log, relayCtx("b1"))
	if e.Outcome != "unmeasured" || len(env.sleeps) > 10 {
		t.Fatalf("entry %+v sleeps %v", e, env.sleeps)
	}
}

func TestSummarizeDoesNotCountUnmeasuredSamplesAsHangs(t *testing.T) {
	es := []shutdowntrial.Entry{
		bootEntry("a", "cold", "x", ArmWol, "unmeasured"),
		bootEntry("b", "cold", "y", ArmNormal, "unmeasured"),
		bootEntry("c", "wol", "z", ArmWol, "off"),
	}
	r := Summarize(es)
	if r.Wol.N != 1 || r.Normal.N != 0 || r.Unmeasured != 2 {
		t.Fatalf("summary %+v", r)
	}
}

func markEntry(resolves, outcome string) shutdowntrial.Entry {
	return shutdowntrial.Entry{Kind: "mark", Resolves: resolves, Outcome: outcome}
}

func TestMarkOverridesAnUnmeasuredSampleWithWhatTheUserSaw(t *testing.T) {
	es := []shutdowntrial.Entry{bootEntry("b1", "cold", "arm1", ArmWol, "unmeasured"), markEntry("arm1", "hung_or_unwoken")}
	r := Summarize(es)
	if r.Wol.N != 1 || r.Wol.Off != 0 || r.Unmeasured != 0 {
		t.Fatalf("summary %+v", r)
	}
}

func TestMarkCanTurnAHangIntoOff(t *testing.T) {
	es := []shutdowntrial.Entry{bootEntry("b1", "cold", "arm1", ArmNormal, "hung_or_unwoken"), markEntry("arm1", "off")}
	if r := Summarize(es); r.Normal.Off != 1 {
		t.Fatalf("summary %+v", r)
	}
}

func TestMarkRecordsTheLatestResolvedShutdown(t *testing.T) {
	log := seed(t, []shutdowntrial.Entry{
		bootEntry("b1", "cold", "armA", ArmWol, "unmeasured"),
		bootEntry("b2", "cold", "", "", ""),
	})
	e, err := Mark(log, "hung", "forced after a black screen", "", ctx("b3", 0))
	if err != nil {
		t.Fatal(err)
	}
	if e.Kind != "mark" || e.Resolves != "armA" || e.Outcome != "hung_or_unwoken" || e.Note == "" {
		t.Fatalf("entry %+v", e)
	}
	if got, _ := log.Read(); len(got) != 3 {
		t.Fatalf("log %+v", got)
	}
}

func TestMarkRejectsABadOutcomeAndAnEmptyHistory(t *testing.T) {
	if _, err := Mark(seed(t, []shutdowntrial.Entry{bootEntry("b1", "cold", "armA", ArmWol, "unmeasured")}), "maybe", "", "", ctx("b2", 0)); err == nil {
		t.Fatal("accepted a bad outcome")
	}
	if _, err := Mark(newLog(t), "off", "", "", ctx("b2", 0)); err == nil {
		t.Fatal("marked an empty history")
	}
}

func TestMarkUnknownTurnsASampleIntoUnmeasured(t *testing.T) {
	es := []shutdowntrial.Entry{bootEntry("b1", "cold", "arm1", ArmNormal, "hung_or_unwoken"), markEntry("arm1", "unmeasured")}
	r := Summarize(es)
	if r.Normal.N != 0 || r.Unmeasured != 1 {
		t.Fatalf("summary %+v", r)
	}
}

func TestMarkUnknownIsAcceptedAndStoredAsUnmeasured(t *testing.T) {
	log := seed(t, []shutdowntrial.Entry{bootEntry("b1", "cold", "arm1", ArmNormal, "hung_or_unwoken")})
	e, err := Mark(log, "unknown", "not sure what I saw", "", ctx("b2", 0))
	if err != nil || e.Outcome != "unmeasured" || e.Resolves != "arm1" {
		t.Fatalf("entry %+v err %v", e, err)
	}
}

func TestMarkTargetsAnOlderShutdownByBootIdPrefix(t *testing.T) {
	log := seed(t, []shutdowntrial.Entry{
		bootEntry("b1", "cold", "e0c8a5fe-7083", ArmNormal, "hung_or_unwoken"),
		bootEntry("b2", "alarm", "27121c69-7e43", ArmUnload, "off"),
	})
	e, err := Mark(log, "unknown", "", "e0c8a5fe", ctx("b3", 0))
	if err != nil || e.Resolves != "e0c8a5fe-7083" {
		t.Fatalf("entry %+v err %v", e, err)
	}
}

func TestMarkTargetThatMatchesNothingOrTooMuchIsRejected(t *testing.T) {
	log := seed(t, []shutdowntrial.Entry{
		bootEntry("b1", "cold", "aaaa1111", ArmNormal, "off"),
		bootEntry("b2", "cold", "aaaa2222", ArmNormal, "off"),
	})
	if _, err := Mark(log, "off", "", "zzzz", ctx("b3", 0)); err == nil {
		t.Fatal("accepted an unknown target")
	}
	if _, err := Mark(log, "off", "", "aaaa", ctx("b3", 0)); err == nil {
		t.Fatal("accepted an ambiguous target")
	}
	if _, err := Mark(log, "off", "", "ab", ctx("b3", 0)); err == nil {
		t.Fatal("accepted a target shorter than 4 characters")
	}
}

func usesWol(t *testing.T, es []shutdowntrial.Entry) bool {
	t.Helper()
	env := newEnv()
	log := seed(t, es)
	if err := Shutdown(env, log, relayCtx("b0"), func(string) {}); err != nil {
		t.Fatal(err)
	}
	for _, op := range env.ops {
		if strings.HasPrefix(op, "exchange") {
			return true
		}
	}
	return false
}

func TestFirstShutdownIgnoresUnattendedChainSamplesWhenBalancingWol(t *testing.T) {
	es := []shutdowntrial.Entry{
		bootEntry("h1", "cold", "", "", ""),
		bootEntry("c1", "alarm", "h1", ArmNormal, "off"),
		bootEntry("c2", "alarm", "c1", ArmNormal, "off"),
		bootEntry("c3", "alarm", "c2", ArmNormal, "off"),
		bootEntry("h2", "cold", "c3", ArmNone, "unmeasured"),
		bootEntry("w1", "wol", "x", ArmWol, "off"),
		bootEntry("w2", "wol", "y", ArmWol, "hung_or_unwoken"),
		bootEntry("b0", "cold", "", "", ""),
	}
	if usesWol(t, es) {
		t.Fatal("wol used although it is ahead of the human alarm-armed shutdowns")
	}
}

func TestFirstShutdownCountsOnlyMeasuredHumanShutdownsForWol(t *testing.T) {
	es := []shutdowntrial.Entry{
		bootEntry("h1", "cold", "u1", ArmWol, "unmeasured"),
		bootEntry("h2", "cold", "u2", ArmWol, "unmeasured"),
		bootEntry("h3", "cold", "u3", ArmNormal, "off"),
		bootEntry("b0", "cold", "", "", ""),
	}
	if !usesWol(t, es) {
		t.Fatal("wol not used although no measured wol sample exists")
	}
}

func TestFirstShutdownAppliesMarksWhenBalancingWol(t *testing.T) {
	es := []shutdowntrial.Entry{
		bootEntry("h1", "cold", "u1", ArmWol, "hung_or_unwoken"),
		bootEntry("h2", "cold", "u2", ArmWol, "off"),
		bootEntry("h3", "cold", "u3", ArmNormal, "off"),
		markEntry("u1", "unmeasured"),
		bootEntry("b0", "cold", "", "", ""),
	}
	if !usesWol(t, es) {
		t.Fatal("a sample marked unknown still counted")
	}
}
