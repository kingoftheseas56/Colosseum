package httpserver

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"testing/synctest"
	"time"

	"github.com/kingoftheseas56/Colosseum-Account-Service/internal/account"
)

func TestIdlePollsPostgres(t *testing.T) {
	t.Setenv("SINGLE_INSTANCE_IDLE_POLLS", "true")
	pool, handler, session := newPollingFixture(t)
	send := func(method, path, token, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body))
		r.Header.Set("Authorization", "Bearer "+token)
		if body != "" {
			r.Header.Set("Content-Type", "application/json")
		}
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r)
		return w
	}
	expect := func(w *httptest.ResponseRecorder, code int, contains string) {
		t.Helper()
		if w.Code != code || !strings.Contains(w.Body.String(), contains) {
			t.Fatalf("got status %d, want %d and %q", w.Code, code, contains)
		}
	}
	const syncPath = "/v1/sync/pull?after=0"
	const approvals = "/v1/approvals?wait_seconds=1"
	token := session.AccessToken
	expect(send("PUT", "/v1/security/new-device-protection", token, `{"enabled":true}`), 200, "")
	expect(send("GET", syncPath, token, ""), 200, `"entries":[]`)
	expect(send("GET", approvals, token, ""), 200, `"approvals":[]`)
	baseline := pool.Stat().AcquireCount()
	for range 10 {
		expect(send("GET", syncPath, token, ""), 200, `"entries":[]`)
	}
	expect(send("GET", approvals, token, ""), 200, `"approvals":[]`)
	if delta := pool.Stat().AcquireCount() - baseline; delta != 0 {
		t.Fatalf("idle polls acquired %d connections", delta)
	}
	expect(send("GET", "/v1/sync/pull?after=1", token, ""), 200, "")
	if pool.Stat().AcquireCount() == baseline {
		t.Fatal("different cursor reused empty result")
	}
	expect(send("GET", syncPath, "invalid", ""), 401, "")
	expect(send("GET", "/v1/sync/pull?after=bad", token, ""), 400, "")
	done := make(chan *httptest.ResponseRecorder, 1)
	baseline = pool.Stat().AcquireCount()
	go func() { done <- send("GET", "/v1/approvals?wait_seconds=25", token, "") }()
	deadline := time.Now().Add(3 * time.Second)
	for pool.Stat().AcquireCount() < baseline+2 {
		if time.Now().After(deadline) {
			t.Fatal("approval poll did not reach database")
		}
		time.Sleep(10 * time.Millisecond)
	}
	expect(send("POST", "/v1/sessions", "", `{"username":"Nuvio_HTTP_Compatibility","password":"Mango river lantern stone 773!","device_install_id":"22222222-2222-4222-8222-222222222222","device_label":"Second device","platform":"Windows"}`), 202, "challenge_token")
	select {
	case w := <-done:
		expect(w, 200, "Second device")
	case <-time.After(3 * time.Second):
		t.Fatal("approval did not wake on sign-in")
	}
	expect(send("GET", syncPath, token, ""), 200, "")
	expect(send("DELETE", "/v1/sessions/current", token, ""), 204, "")
	expect(send("GET", syncPath, token, ""), 401, "")
}

func TestIdlePollExpiryAndConcurrentWrite(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		p := newIdlePolls()
		calls := 0
		h := p.wrap(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			calls++
			if calls == 1 {
				p.invalidate()
			}
			if calls >= 3 {
				w.WriteHeader(401)
				return
			}
			ctx := context.WithValue(r.Context(), authContextKey{}, account.AuthenticatedSession{AccessExpiresAt: time.Now().Add(time.Minute)})
			if !deferEmptyPoll(r.WithContext(ctx)) {
				writeJSON(w, 200, []int{})
			}
		}))
		get := func() int {
			w := httptest.NewRecorder()
			h.ServeHTTP(w, httptest.NewRequest("GET", "/v1/sync/pull?after=1", nil))
			return w.Code
		}
		if get() != 200 || calls != 2 {
			t.Fatal("racing write must force new read")
		}
		if get() != 401 || calls != 3 {
			t.Fatal("raced result was cached")
		}
		calls = 1
		if get() != 200 || get() != 200 || calls != 2 {
			t.Fatal("empty poll not reused")
		}
		time.Sleep(time.Minute)
		if get() != 401 || calls != 3 {
			t.Fatal("expired session reused")
		}
	})
}
