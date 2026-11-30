package httpserver

import (
	"context"
	"crypto"
	"crypto/rand"
	"crypto/rsa"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/coreos/go-oidc/v3/oidc"
	"github.com/go-jose/go-jose/v4"
	"github.com/go-jose/go-jose/v4/jwt"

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
	for name, value := range map[string]string{
		"other application": makeProof("another-client", nonce, now.Add(time.Minute)),
		"other attempt":     makeProof(client, "other-nonce", now.Add(time.Minute)),
		"expired":           makeProof(client, nonce, now.Add(-time.Second)),
	} {
		t.Run(name, func(t *testing.T) {
			proof := googleProofRequest{
				googleChallengeRequest: googleChallengeRequest{Platform: "android"},
				Nonce:                  nonce, IDToken: value,
			}
			if _, err := verifier.verify(context.Background(), proof); !errors.Is(err, account.ErrInvalidCredentials) {
				t.Fatalf("unexpected acceptance of invalid proof: %v", err)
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
