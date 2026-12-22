package main

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"strings"
	"testing"
	"testing/synctest"
	"time"

	"github.com/kingoftheseas56/Colosseum-Account-Service/internal/account"
)

type fakeMaintenanceRunner struct {
	calls         int
	onRun         func()
	options       []account.MaintenanceOptions
	hasDeadline   bool
	returnedError error
}

func (f *fakeMaintenanceRunner) RunOnce(ctx context.Context, options account.MaintenanceOptions) error {
	f.calls++
	if f.onRun != nil {
		f.onRun()
	}
	f.options = append(f.options, options)
	_, f.hasDeadline = ctx.Deadline()
	return f.returnedError
}

func TestRunMaintenancePassUsesBoundedMaintenanceRunner(t *testing.T) {
	var logs bytes.Buffer
	runner := &fakeMaintenanceRunner{
		returnedError: errors.New("database password sentinel"),
	}

	runMaintenancePass(context.Background(), slog.New(slog.NewJSONHandler(&logs, nil)), runner)

	if runner.calls != 1 {
		t.Fatalf("RunOnce calls = %d, want 1", runner.calls)
	}
	if !runner.hasDeadline {
		t.Fatal("maintenance pass did not set a deadline")
	}
	if len(runner.options) != 1 || runner.options[0] != (account.MaintenanceOptions{}) {
		t.Fatalf("RunOnce options = %#v, want zero options", runner.options)
	}
	if strings.Contains(logs.String(), "password sentinel") {
		t.Fatalf("maintenance diagnostic leaked internal error: %q", logs.String())
	}
}

func TestMaintenanceSleepsUntilDatabaseActivity(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		ctx, cancel := context.WithCancel(context.Background())
		defer cancel()
		var acquisitions int64
		runner := &fakeMaintenanceRunner{onRun: func() { acquisitions += 5 }}
		go runMaintenance(ctx, slog.Default(), runner, func() int64 { return acquisitions })
		synctest.Wait()
		check := func(elapsed time.Duration, want int) {
			t.Helper()
			time.Sleep(elapsed)
			synctest.Wait()
			if runner.calls != want {
				t.Fatalf("after %v: got %d maintenance passes, want %d", elapsed, runner.calls, want)
			}
		}
		check(10*time.Minute, 0)
		acquisitions += 3
		check(time.Minute, 1)
		check(30*time.Minute, 1)
		acquisitions++
		check(time.Minute, 2)
		cancel()
		synctest.Wait()
		acquisitions++
		check(time.Minute, 2)
	})
}
