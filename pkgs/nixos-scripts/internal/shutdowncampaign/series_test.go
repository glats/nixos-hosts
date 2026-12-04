package shutdowncampaign

import (
	"reflect"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/glats/nixos-scripts/internal/shutdowntrial"
)

func seriesEntry(name string) shutdowntrial.Entry {
	return shutdowntrial.Entry{Kind: "series", Trial: "campaign", Note: name}
}

func warmupEntry(name string) shutdowntrial.Entry {
	return shutdowntrial.Entry{Kind: "series", Trial: "campaign", Note: name, Reason: "warmup"}
}

func TestStartSeriesRecordsTheName(t *testing.T) {
	log := newLog(t)
	e, err := StartSeries(log, "ec-reset", ctx("b1", 0))
	if err != nil {
		t.Fatal(err)
	}
	got, _ := log.Read()
	if len(got) != 1 || got[0].Kind != "series" || got[0].Note != "ec-reset" || got[0].BootID != "b1" || e.Note != "ec-reset" {
		t.Fatalf("entries %+v", got)
	}
	if CurrentSeries(got) != "ec-reset" {
		t.Fatalf("current series %q", CurrentSeries(got))
	}
}

func TestStartSeriesRejectsAnEmptyOrSpacedName(t *testing.T) {
	for _, name := range []string{"", "ec reset", "a/b"} {
		log := newLog(t)
		if _, err := StartSeries(log, name, ctx("b1", 0)); err == nil {
			t.Fatalf("accepted %q", name)
		}
		if got, _ := log.Read(); len(got) != 0 {
			t.Fatalf("recorded %q: %+v", name, got)
		}
	}
}

func TestSeriesHumanShutdownIsMeasuredByWolWithoutAlarm(t *testing.T) {
	env := newEnv()
	wake := t0.Add(AlarmDelay).Unix()
	env.reply = "ACK b0 " + strconv.FormatInt(wake, 10)
	log := seed(t, []shutdowntrial.Entry{seriesEntry("ec-reset"), bootEntry("b0", "cold", "", "", "")})
	if err := Shutdown(env, log, relayCtx("b0"), func(string) {}); err != nil {
		t.Fatal(err)
	}
	want := []string{"exchange " + relayAddr + " ARM b0 300", "write " + AlarmPath + "=0"}
	if !reflect.DeepEqual(env.ops, want) {
		t.Fatalf("ops %v, want %v", env.ops, want)
	}
	entries, _ := log.Read()
	last := entries[len(entries)-1]
	if last.Kind != "arm" || last.Arm != ArmWol || last.AlarmUnix != wake || last.Error != "" {
		t.Fatalf("last %+v", last)
	}
}

func TestSeriesChainShutdownsAreMeasuredAsWolShort(t *testing.T) {
	env := newEnv()
	env.reply = "ACK b1 123"
	log := seed(t, []shutdowntrial.Entry{
		seriesEntry("ec-reset"),
		bootEntry("b0", "cold", "", "", ""),
		armEntry("b0", ArmWol, 1),
		bootEntry("b1", "wol", "b0", ArmWol, "off"),
	})
	if err := Shutdown(env, log, relayCtx("b1"), func(string) {}); err != nil {
		t.Fatal(err)
	}
	entries, _ := log.Read()
	last := entries[len(entries)-1]
	if last.Arm != ArmWolShort || last.AlarmUnix != 123 {
		t.Fatalf("last %+v", last)
	}
	for _, op := range env.ops {
		if strings.HasPrefix(op, "write "+AlarmPath+"=") && op != "write "+AlarmPath+"=0" {
			t.Fatalf("armed the alarm: %v", env.ops)
		}
	}
}

func TestSeriesStopsMeasuringAfterTheChainLimit(t *testing.T) {
	env := newEnv()
	env.reply = "ACK b3 123"
	log := seed(t, []shutdowntrial.Entry{
		seriesEntry("ec-reset"),
		bootEntry("b0", "cold", "", "", ""),
		armEntry("b0", ArmWol, 1),
		bootEntry("b1", "wol", "b0", ArmWol, "off"),
		armEntry("b1", ArmWolShort, 2),
		bootEntry("b2", "wol", "b1", ArmWolShort, "off"),
		armEntry("b2", ArmWolShort, 3),
		bootEntry("b3", "wol", "b2", ArmWolShort, "off"),
	})
	if err := Shutdown(env, log, relayCtx("b3"), func(string) {}); err != nil {
		t.Fatal(err)
	}
	if want := []string{"write " + AlarmPath + "=0"}; !reflect.DeepEqual(env.ops, want) {
		t.Fatalf("ops %v, want %v", env.ops, want)
	}
	entries, _ := log.Read()
	if last := entries[len(entries)-1]; last.Arm != ArmNone || last.AlarmUnix != 0 {
		t.Fatalf("last %+v", last)
	}
}

func TestSeriesShutdownWithoutRelayAnswerIsUnmeasured(t *testing.T) {
	env := newEnv()
	env.reply = "NOPE"
	log := seed(t, []shutdowntrial.Entry{seriesEntry("ec-reset")})
	if err := Shutdown(env, log, relayCtx("b0"), func(string) {}); err != nil {
		t.Fatal(err)
	}
	entries, _ := log.Read()
	last := entries[len(entries)-1]
	if last.Arm != ArmNone || last.AlarmUnix != 0 || !strings.Contains(last.Error, "relay") {
		t.Fatalf("last %+v", last)
	}
	if env.ops[len(env.ops)-1] != "write "+AlarmPath+"=0" {
		t.Fatalf("alarm not cleared: %v", env.ops)
	}
}

func TestBootInsideTheWindowOfAWolShortArmIsAWolWake(t *testing.T) {
	wake := t0.Add(-70 * time.Second).Unix()
	log := seed(t, []shutdowntrial.Entry{armEntry("b0", ArmWolShort, wake)})
	e, err := Boot(newEnv(), log, ctx("b1", 0))
	if err != nil {
		t.Fatal(err)
	}
	if e.Reason != "wol" || e.Outcome != "off" || e.Arm != ArmWolShort {
		t.Fatalf("entry %+v", e)
	}
}

func TestBootConfirmsAWolShortHangWithTheRelay(t *testing.T) {
	env := newEnv()
	env.reply = "SENT b0 123"
	log := seed(t, []shutdowntrial.Entry{armEntry("b0", ArmWolShort, t0.Add(-2*time.Hour).Unix())})
	e, err := Boot(env, log, relayCtx("b1"))
	if err != nil {
		t.Fatal(err)
	}
	if e.Outcome != "hung_or_unwoken" {
		t.Fatalf("entry %+v", e)
	}
}

func TestSummarizeCountsWolShortApart(t *testing.T) {
	r := Summarize(boots(ArmWol, 2, 1, ArmWolShort, 3, 2))
	if r.Wol != group(2, 1) || r.WolShort != group(3, 2) || r.WolWakes != 3 {
		t.Fatalf("summary %+v", r)
	}
}

func TestDiagnoseSeries(t *testing.T) {
	cases := []struct {
		name string
		es   []shutdowntrial.Entry
		code string
	}{
		{"too few", boots(ArmWol, 4, 4, ArmWolShort, 9, 9), ""},
		{"all off", boots(ArmWol, 5, 5, ArmWolShort, 5, 5), CodeSeriesOff},
		{"uptime matters", boots(ArmWol, 5, 2, ArmWolShort, 10, 10), CodeUptime},
		{"short worse", boots(ArmWol, 10, 10, ArmWolShort, 5, 2), CodeShortWorse},
		{"not separated", boots(ArmWol, 5, 3, ArmWolShort, 8, 6), CodeUptimeNotSeparated},
		{"wol never woke", boots(ArmWol, 2, 0, ArmWolShort, 1, 0), CodeWolUnreliable},
	}
	for _, tc := range cases {
		d := DiagnoseSeries(Summarize(tc.es))
		if d.Code != tc.code || d.Conclusive != (tc.code != "") {
			t.Errorf("%s: diagnosis %+v", tc.name, d)
		}
	}
}

func TestReportInASeriesReadsOnlyTheSeries(t *testing.T) {
	env := newEnv()
	env.files[ReportedPath] = CodeNotSeparated
	history := boots(ArmNormal, 5, 5, ArmUnload, 5, 4, ArmWol, 5, 2)
	es := append(history, seriesEntry("ec-reset"))
	es = append(es, boots(ArmWol, 5, 5, ArmWolShort, 5, 5)...)
	log := seed(t, es)
	text, err := Report(env, log, ctx("b9", 0), func(string) {})
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(text, "Code: ec-reset/"+CodeSeriesOff) || !strings.Contains(text, "ec-reset") {
		t.Fatalf("text %q", text)
	}
	if !strings.Contains(strings.Join(env.ops, "\n"), "write "+ReportedPath+"=ec-reset/"+CodeSeriesOff) {
		t.Fatalf("ops %v", env.ops)
	}
	env.files[ReportedPath] = "ec-reset/" + CodeSeriesOff
	env.ops = nil
	if again, err := Report(env, log, ctx("b9", 0), func(string) {}); err != nil || again != "" || len(env.ops) != 0 {
		t.Fatalf("not idempotent: %q %v %v", again, err, env.ops)
	}
}

func TestReportInAFreshSeriesIgnoresTheHistoricalConclusion(t *testing.T) {
	env := newEnv()
	es := append(boots(ArmNormal, 5, 5, ArmUnload, 5, 4, ArmWol, 5, 2), seriesEntry("ec-reset"))
	text, err := Report(env, seed(t, es), ctx("b9", 0), func(string) {})
	if err != nil || text != "" || len(env.ops) != 0 {
		t.Fatalf("got %q %v %v", text, err, env.ops)
	}
}

func TestBriefInASeriesShowsLongAndShortCounts(t *testing.T) {
	es := append(boots(ArmNormal, 5, 5), seriesEntry("ec-reset"))
	es = append(es, boots(ArmWol, 2, 1, ArmWolShort, 4, 3)...)
	line := Brief(es, false, "")
	if strings.Contains(line, "\n") || !strings.Contains(line, "ec-reset") || !strings.Contains(line, "long 1/2") || !strings.Contains(line, "short 3/4") || strings.Contains(line, "normal") {
		t.Fatalf("brief %q", line)
	}
	if len(line) > 60 {
		t.Fatalf("too long (%d): %q", len(line), line)
	}
}

func TestEnsureSeriesRecordsAWarmupSeriesOnce(t *testing.T) {
	log := newLog(t)
	started, err := EnsureSeries(log, "ec-reset", ctx("b1", 0))
	if err != nil {
		t.Fatal(err)
	}
	if !started {
		t.Fatal("the first call did not start the series")
	}
	got, _ := log.Read()
	if len(got) != 1 || got[0].Kind != "series" || got[0].Note != "ec-reset" || got[0].Reason != "warmup" || got[0].BootID != "b1" {
		t.Fatalf("entries %+v", got)
	}
	started, err = EnsureSeries(log, "ec-reset", ctx("b2", 0))
	if err != nil {
		t.Fatal(err)
	}
	if started {
		t.Fatal("the second call started the series again")
	}
	if got, _ = log.Read(); len(got) != 1 {
		t.Fatalf("entries %+v", got)
	}
}

func TestEnsureSeriesStartsADifferentName(t *testing.T) {
	log := seed(t, []shutdowntrial.Entry{seriesEntry("old")})
	started, err := EnsureSeries(log, "ec-reset", ctx("b1", 0))
	if err != nil || !started {
		t.Fatalf("started %v err %v", started, err)
	}
	got, _ := log.Read()
	if len(got) != 2 || got[1].Kind != "series" || got[1].Note != "ec-reset" || got[1].Reason != "warmup" {
		t.Fatalf("entries %+v", got)
	}
	if CurrentSeries(got) != "ec-reset" {
		t.Fatalf("current series %q", CurrentSeries(got))
	}
}

func TestEnsureSeriesRecordsNothingForAnEmptyOrInvalidName(t *testing.T) {
	log := newLog(t)
	started, err := EnsureSeries(log, "", ctx("b1", 0))
	if err != nil || started {
		t.Fatalf("empty name: started %v err %v", started, err)
	}
	for _, name := range []string{"ec reset", "a/b"} {
		started, err := EnsureSeries(log, name, ctx("b1", 0))
		if err == nil || started {
			t.Fatalf("%q: started %v err %v", name, started, err)
		}
	}
	if got, _ := log.Read(); len(got) != 0 {
		t.Fatalf("entries %+v", got)
	}
}

func TestWarmupSeriesExcludesTheFirstShutdown(t *testing.T) {
	wake := t0.Add(-70 * time.Second).Unix()
	log := seed(t, []shutdowntrial.Entry{
		warmupEntry("ec-reset"),
		bootEntry("b0", "cold", "", "", ""),
		armEntry("b0", ArmWol, wake),
	})
	e, err := Boot(newEnv(), log, ctx("b1", 0))
	if err != nil {
		t.Fatal(err)
	}
	if e.Reason != "wol" || e.Outcome != "unmeasured" || e.Arm != ArmWol {
		t.Fatalf("entry %+v", e)
	}
}

func TestWarmupSeriesMeasuresTheLaterShutdowns(t *testing.T) {
	wake := t0.Add(-70 * time.Second).Unix()
	log := seed(t, []shutdowntrial.Entry{
		warmupEntry("ec-reset"),
		bootEntry("b0", "cold", "", "", ""),
		armEntry("b0", ArmWol, wake),
		bootEntry("b1", "wol", "b0", ArmWol, "unmeasured"),
		armEntry("b1", ArmWolShort, wake),
	})
	e, err := Boot(newEnv(), log, ctx("b2", 0))
	if err != nil {
		t.Fatal(err)
	}
	if e.Reason != "wol" || e.Outcome != "off" || e.Arm != ArmWolShort {
		t.Fatalf("entry %+v", e)
	}
}

func TestManualSeriesMeasuresTheFirstShutdown(t *testing.T) {
	wake := t0.Add(-70 * time.Second).Unix()
	log := seed(t, []shutdowntrial.Entry{
		seriesEntry("ec-reset"),
		bootEntry("b0", "cold", "", "", ""),
		armEntry("b0", ArmWol, wake),
	})
	e, err := Boot(newEnv(), log, ctx("b1", 0))
	if err != nil {
		t.Fatal(err)
	}
	if e.Reason != "wol" || e.Outcome != "off" || e.Arm != ArmWol {
		t.Fatalf("entry %+v", e)
	}
}

func TestWarmupBootCountsAsUnmeasuredAndNotAsAWolSample(t *testing.T) {
	wake := t0.Add(-70 * time.Second).Unix()
	log := seed(t, []shutdowntrial.Entry{
		warmupEntry("ec-reset"),
		bootEntry("b0", "cold", "", "", ""),
		armEntry("b0", ArmWol, wake),
	})
	e, err := Boot(newEnv(), log, ctx("b1", 0))
	if err != nil {
		t.Fatal(err)
	}
	if e.Outcome != "unmeasured" {
		t.Fatalf("entry %+v", e)
	}
	entries, _ := log.Read()
	r := Summarize(entries)
	if r.Unmeasured != 1 || r.Wol.N != 0 || r.WolShort.N != 0 {
		t.Fatalf("summary %+v", r)
	}
	if r.WolWakes != 1 {
		t.Fatalf("summary %+v", r)
	}
}
