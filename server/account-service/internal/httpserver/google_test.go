package httpserver

import (
	"context"
	"crypto"
	"crypto/rand"
	"crypto/rsa"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/coreos/go-oidc/v3/oidc"
	"github.com/go-jose/go-jose/v4"
	"github.com/go-jose/go-jose/v4/jwt"
	"golang.org/x/oauth2"

	"github.com/kingoftheseas56/Colosseum-Account-Service/internal/account"
)

func TestGoogleProofRequiresConfiguredAudienceNonceAndExpiry(t *testing.T) {
	privateKey, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	signer, err := jose.NewSigner(jose.SigningKey{Algorithm: jose.RS256, Key: privateKey}, nil)
	if err != nil {
		t.Fatal(err)
	}
	now := time.Now()
	const client = "colosseum-android-web-client"
	const nonce = "synthetic-issued-nonce"
	const subject = "stable-fixture-subject"
	verifier := &GoogleIdentity{
		androidVerifier: oidc.NewVerifier(googleIssuer,
			&oidc.StaticKeySet{PublicKeys: []crypto.PublicKey{&privateKey.PublicKey}},
			&oidc.Config{ClientID: client, Now: func() time.Time { return now }}),
	}

	makeProof := func(audience, tokenNonce string, expiry time.Time) string {
		t.Helper()
		value, err := jwt.Signed(signer).Claims(jwt.Claims{
			Issuer: googleIssuer, Subject: subject, Audience: jwt.Audience{audience},
			IssuedAt: jwt.NewNumericDate(now.Add(-time.Minute)), Expiry: jwt.NewNumericDate(expiry),
		}).Claims(map[string]any{"nonce": tokenNonce, "email": "ignored@example.test"}).Serialize()
		if err != nil {
			t.Fatal(err)
		}
		return value
	}
	result, err := verifier.verify(context.Background(), googleProofRequest{
		googleChallengeRequest: googleChallengeRequest{Platform: "android"},
		Nonce:                  nonce, IDToken: makeProof(client, nonce, now.Add(time.Minute)),
	})
	if err != nil || result != subject {
		t.Fatalf("verified proof did not return the provider subject: %q, %v", result, err)
	}
	for name, failure := range map[string]struct {
		token string
		stage string
	}{
		"other application": {makeProof("another-client", nonce, now.Add(time.Minute)), "token_validation"},
		"other attempt":     {makeProof(client, "other-nonce", now.Add(time.Minute)), "nonce_mismatch"},
		"expired":           {makeProof(client, nonce, now.Add(-time.Second)), "token_validation"},
	} {
		t.Run(name, func(t *testing.T) {
			proof := googleProofRequest{
				googleChallengeRequest: googleChallengeRequest{Platform: "android"},
				Nonce:                  nonce, IDToken: failure.token,
			}
			_, err := verifier.verify(context.Background(), proof)
			if !errors.Is(err, account.ErrInvalidCredentials) || err.Error() != failure.stage {
				t.Fatalf("expected rejected proof with diagnostic %q, got %v", failure.stage, err)
			}
		})
	}
}

type googleTestTransport func(*http.Request) (*http.Response, error)

func (transport googleTestTransport) RoundTrip(request *http.Request) (*http.Response, error) {
	return transport(request)
}

func TestGoogleDesktopProofFailuresDoNotRetainProviderDetails(t *testing.T) {
	google := NewGoogleIdentity(context.Background(), "", "fixture-desktop", "fixture-secret")
	const redirect = "http://127.0.0.1:32100/colosseum/google/callback"
	for _, test := range []struct {
		name   string
		code   string
		status int
		body   string
		want   string
	}{
		{"missing authorization code", "", 0, "", "malformed_proof"},
		{"invalid client", "fixture-code", http.StatusUnauthorized,
			`{"error":"invalid_client","error_description":"fixture-secret","error_uri":"https://example.test/fixture-secret"}`,
			"code_exchange: invalid_client"},
		{"invalid grant", "fixture-code", http.StatusBadRequest,
			`{"error":"invalid_grant","error_description":"fixture-code"}`, "code_exchange: invalid_grant"},
		{"unrecognized provider error", "fixture-code", http.StatusBadRequest,
			`{"error":"fixture-personal@example.test","error_description":"fixture-secret"}`, "code_exchange"},
		{"missing ID token", "fixture-code", http.StatusOK,
			`{"access_token":"fixture-access-token","token_type":"Bearer","expires_in":3600}`, "missing_id_token"},
	} {
		t.Run(test.name, func(t *testing.T) {
			client := &http.Client{Transport: googleTestTransport(func(_ *http.Request) (*http.Response, error) {
				if test.status == 0 {
					t.Fatal("malformed proof attempted a token exchange")
				}
				return &http.Response{
					StatusCode: test.status,
					Header:     http.Header{"Content-Type": {"application/json"}},
					Body:       io.NopCloser(strings.NewReader(test.body)),
				}, nil
			})}
			ctx := context.WithValue(context.Background(), oauth2.HTTPClient, client)
			_, err := google.verify(ctx, googleProofRequest{
				googleChallengeRequest: googleChallengeRequest{Platform: "windows"},
				Code:                   test.code,
				CodeVerifier:           strings.Repeat("A", 43),
				RedirectURI:            redirect,
				Nonce:                  "fixture-nonce",
			})
			if !errors.Is(err, account.ErrInvalidCredentials) || err.Error() != test.want {
				t.Fatalf("expected rejected proof with diagnostic %q, got %v", test.want, err)
			}
		})
	}
}

func TestGoogleRouteDisabledWithoutClient(t *testing.T) {
	handler := New(nil, nil, time.Second, nil)
	response := httptest.NewRecorder()
	handler.ServeHTTP(response, httptest.NewRequest(http.MethodGet,
		"/v1/google/availability?platform=windows", nil))
	if response.Code != http.StatusOK || !strings.Contains(response.Body.String(), `"available":false`) ||
		!strings.Contains(response.Body.String(), `"continue_available":false`) ||
		!strings.Contains(response.Body.String(), `"supports_unselected_username":false`) {
		t.Fatalf("unexpected availability: %d %s", response.Code, response.Body)
	}
	response = httptest.NewRecorder()
	handler.ServeHTTP(response, httptest.NewRequest(http.MethodPost, "/v1/google/start",
		strings.NewReader(`{"platform":"windows","purpose":"signup","device_install_id":"11111111-1111-4111-8111-111111111111"}`)))
	if response.Code != http.StatusServiceUnavailable {
		t.Fatalf("disabled provider start returned %d", response.Code)
	}
	response = httptest.NewRecorder()
	handler.ServeHTTP(response, httptest.NewRequest(http.MethodPost, "/v1/google/finish",
		strings.NewReader(`{"platform":"windows","purpose":"continue"}`)))
	if response.Code != http.StatusServiceUnavailable {
		t.Fatalf("disabled provider continuation returned %d", response.Code)
	}
}

func TestGoogleAvailabilityAcceptsNativePlatformNames(t *testing.T) {
	handler := NewWithGoogle(nil, nil, &GoogleIdentity{
		desktopClientID: "windows-client",
		androidClientID: "android-client",
	}, time.Second, nil)
	for _, platform := range []string{"Windows", "Android", "Linux", "macOS"} {
		response := httptest.NewRecorder()
		handler.ServeHTTP(response, httptest.NewRequest(http.MethodGet,
			"/v1/google/availability?platform="+platform, nil))
		if response.Code != http.StatusOK || !strings.Contains(response.Body.String(), `"available":true`) ||
			!strings.Contains(response.Body.String(), `"continue_available":true`) ||
			!strings.Contains(response.Body.String(), `"supports_unselected_username":true`) {
			t.Fatalf("%s availability: %d %s", platform, response.Code, response.Body)
		}
	}
}
