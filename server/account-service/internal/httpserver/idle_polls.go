package httpserver

import (
	"context"
	"crypto/sha256"
	"net/http"
	"sync"
	"time"

	"github.com/kingoftheseas56/Colosseum-Account-Service/internal/account"
)

// Only for a single writer process. Never store a bearer, an authenticated
// session or a nonempty response. A cache hit can ONLY return "no changes".
type idlePolls struct {
	mu      sync.Mutex
	changed chan struct{}
	empty   map[pollKey]time.Time
}

type pollKey struct {
	authorization, target [32]byte
}

type emptyPollKey struct{}

// The normal authenticated handler hands an empty response back to wrap.
// All data, authentication failures and other errors go straight to the client.
func deferEmptyPoll(r *http.Request) bool {
	expiry, ok := r.Context().Value(emptyPollKey{}).(*time.Time)
	if !ok {
		return false
	}
	*expiry = authenticated(r).AccessExpiresAt
	return true
}

func newIdlePolls() *idlePolls {
	return &idlePolls{changed: make(chan struct{}), empty: make(map[pollKey]time.Time)}
}

func (p *idlePolls) invalidate() {
	p.mu.Lock()
	defer p.mu.Unlock()
	clear(p.empty)
	close(p.changed)
	p.changed = make(chan struct{})
}

func (p *idlePolls) wrap(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			// Includes sign-in, recovery, token rotation, revocation and sync writes.
			// Invalidate even on errors: a handler may already have committed.
			defer func() {
				if r.Pattern != "" {
					p.invalidate()
				}
			}()
		}
		wait := 0
		if r.Method == http.MethodGet && r.URL.Path == "/v1/approvals" {
			wait = waitSeconds(r)
		}
		if wait == 0 && !(r.Method == http.MethodGet && r.URL.Path == "/v1/sync/pull") {
			next.ServeHTTP(w, r)
			return
		}
		key := pollKey{
			authorization: sha256.Sum256([]byte(r.Header.Get("Authorization"))),
			target:        sha256.Sum256([]byte(r.URL.RequestURI())),
		}
		deadline := time.Now().Add(time.Duration(wait) * time.Second)
		for {
			if r.Context().Err() != nil {
				return
			}
			p.mu.Lock()
			changed := p.changed
			expires := p.empty[key]
			p.mu.Unlock()
			hit := time.Now().Before(expires)
			if !hit {
				expires = time.Time{}
				next.ServeHTTP(w, r.WithContext(context.WithValue(r.Context(), emptyPollKey{}, &expires)))
				if expires.IsZero() {
					return
				}
				p.mu.Lock()
				if changed != p.changed {
					// A write raced authentication or the read. Never publish that result.
					p.mu.Unlock()
					if wait > 0 {
						if time.Now().Before(deadline) {
							continue
						}
						// A retry must not start a second full long poll.
						writeJSON(w, http.StatusOK, map[string]any{"approvals": []any{}})
						return
					}
					next.ServeHTTP(w, r)
					return
				}
				if len(p.empty) >= 2048 {
					clear(p.empty)
				}
				p.empty[key] = expires
				p.mu.Unlock()
			}
			if wait > 0 && time.Now().Before(deadline) && time.Now().Before(expires) {
				until := deadline
				if expires.Before(until) {
					until = expires
				}
				select {
				case <-r.Context().Done():
					return
				case <-changed:
					if time.Now().Before(deadline) {
						continue
					}
				case <-time.After(time.Until(until)):
					if !time.Now().Before(expires) {
						continue
					}
				}
			}
			if d, ok := w.(*diagnosticsResponseWriter); ok {
				d.idleHit = hit
			}
			if wait > 0 {
				writeJSON(w, http.StatusOK, map[string]any{"approvals": []any{}})
			} else {
				writeJSON(w, http.StatusOK, account.SyncPullResponse{ServerTimeMS: time.Now().UnixMilli(), Entries: []account.SyncPullEntry{}})
			}
			return
		}
	})
}
