package httpserver

import (
	"context"
	"crypto"
	"crypto/rand"
	"crypto/rsa"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"testing"
	"time"

	"github.com/coreos/go-oidc/v3/oidc"
	"github.com/go-jose/go-jose/v4"
	"github.com/go-jose/go-jose/v4/jwt"
	"golang.org/x/oauth2"
)

const microsoftTestCallback = "https://account.example/v1/microsoft/callback"

func TestMicrosoftExchangeUsesServerCredentialAndReturnsOnlySubject(t *testing.T) {
	ctx := context.Background()
	privateKey, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	signer, err := jose.NewSigner(jose.SigningKey{Algorithm: jose.RS256, Key: privateKey}, nil)
	if err != nil {
		t.Fatal(err)
	}
	claims := map[string]any{
		"iss": microsoftConsumerIssuer, "aud": "test-client",
		"sub": "microsoft-subject", "nonce": "bound-nonce", "tid": microsoftConsumerTenant,
		"iat": time.Now().Unix(), "exp": time.Now().Add(time.Minute).Unix(),
		"email": "fixture@example.invalid",
	}
	idToken, err := jwt.Signed(signer).Claims(claims).Serialize()
	if err != nil {
		t.Fatal(err)
	}
	verifier := oauth2.GenerateVerifier()
	tokenEndpoint := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || r.ParseForm() != nil {
			http.Error(w, "invalid token request", http.StatusBadRequest)
			return
		}
		for key, want := range map[string]string{
			"client_id": "test-client", "client_secret": "test-secret",
			"redirect_uri": microsoftTestCallback, "code_verifier": verifier,
			"code": "browser-code", "grant_type": "authorization_code",
		} {
			if r.Form.Get(key) != want {
				t.Errorf("incorrect token form field %s", key)
				http.Error(w, "invalid token request", http.StatusBadRequest)
				return
			}
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]string{
			"id_token": idToken, "access_token": "fixture-access-token", "token_type": "Bearer",
		})
	}))
	defer tokenEndpoint.Close()
	microsoft, err := NewMicrosoftIdentity(ctx, "test-client", "test-secret", microsoftTestCallback)
	if err != nil {
		t.Fatal(err)
	}
	microsoft.oauth.Endpoint.TokenURL = tokenEndpoint.URL
	microsoft.verifier = oidc.NewVerifier(microsoftConsumerIssuer,
		&oidc.StaticKeySet{PublicKeys: []crypto.PublicKey{&privateKey.PublicKey}},
		&oidc.Config{ClientID: "test-client"})
	subject, err := microsoft.exchange(ctx, "browser-code", verifier, "bound-nonce")
	if err != nil || subject != "microsoft-subject" {
		t.Fatalf("unexpected exchange result: %q (%v)", subject, err)
	}
}

func TestMicrosoftAuthorizationUsesPersonalAccountsAndOpenID(t *testing.T) {
	ctx := context.Background()
	microsoft, err := NewMicrosoftIdentity(ctx, "test-client", "test-secret", microsoftTestCallback)
	if err != nil {
		t.Fatal(err)
	}
	verifier := oauth2.GenerateVerifier()
	auth, err := url.Parse(microsoft.authorizationURL("flow-state", "identity-nonce", verifier))
	if err != nil {
		t.Fatal(err)
	}
	if auth.Scheme+"://"+auth.Host+auth.Path != microsoftConsumerAuthorize {
		t.Fatalf("wrong authorization endpoint: %s", auth.Path)
	}
	for key, want := range map[string]string{
		"scope": "openid", "state": "flow-state", "nonce": "identity-nonce",
		"client_id": "test-client", "redirect_uri": microsoftTestCallback,
		"response_type": "code", "response_mode": "form_post",
		"code_challenge_method": "S256", "code_challenge": oauth2.S256ChallengeFromVerifier(verifier),
		"client_secret": "", "code_verifier": "",
	} {
		if got := auth.Query().Get(key); got != want {
			t.Errorf("%s = %q, want %q", key, got, want)
		}
	}
	if _, err := NewMicrosoftIdentity(ctx, "client", "secret", "http://account.example/v1/microsoft/callback"); err == nil {
		t.Fatal("accepted non-HTTPS callback")
	}
	if _, err := NewMicrosoftIdentity(ctx, "client", "", microsoftTestCallback); err == nil {
		t.Fatal("accepted partial setup")
	}
}

func TestMicrosoftIdentityRequiresAudienceIssuerTenantNonceAndExpiry(t *testing.T) {
	ctx := context.Background()
	const clientID = "test-client"
	const nonce = "nonce"
	const sub = "microsoft-account-id"
	privateKey, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	signer, err := jose.NewSigner(jose.SigningKey{Algorithm: jose.RS256, Key: privateKey}, nil)
	if err != nil {
		t.Fatal(err)
	}
	microsoft := &MicrosoftIdentity{verifier: oidc.NewVerifier(
		microsoftConsumerIssuer,
		&oidc.StaticKeySet{PublicKeys: []crypto.PublicKey{&privateKey.PublicKey}},
		&oidc.Config{ClientID: clientID, SupportedSigningAlgs: []string{oidc.RS256}},
	)}
	now := time.Now()
	for _, test := range []struct {
		name, issuer, tenant, audience, tokenNonce string
		expiry                                     time.Time
		want                                       bool
	}{
		{"valid", microsoftConsumerIssuer, microsoftConsumerTenant, clientID, nonce, now.Add(time.Minute), true},
		{"wrong issuer", "https://login.microsoftonline.com/organizations/v2.0", microsoftConsumerTenant, clientID, nonce, now.Add(time.Minute), false},
		{"work tenant", microsoftConsumerIssuer, "a-different-tenant", clientID, nonce, now.Add(time.Minute), false},
		{"wrong audience", microsoftConsumerIssuer, microsoftConsumerTenant, "another-app", nonce, now.Add(time.Minute), false},
		{"wrong nonce", microsoftConsumerIssuer, microsoftConsumerTenant, clientID, "another-flow", now.Add(time.Minute), false},
		{"expired", microsoftConsumerIssuer, microsoftConsumerTenant, clientID, nonce, now.Add(-time.Minute), false},
	} {
		t.Run(test.name, func(t *testing.T) {
			raw, err := jwt.Signed(signer).Claims(jwt.Claims{
				Issuer: test.issuer, Subject: sub, Audience: jwt.Audience{test.audience},
				IssuedAt: jwt.NewNumericDate(now.Add(-2 * time.Minute)), Expiry: jwt.NewNumericDate(test.expiry),
			}).Claims(map[string]any{"tid": test.tenant, "nonce": test.tokenNonce}).Serialize()
			if err != nil {
				t.Fatal(err)
			}
			got, err := microsoft.subject(ctx, raw, nonce)
			if test.want && (got != sub || err != nil) {
				t.Fatalf("valid identity rejected: %v", err)
			}
			if !test.want && (got != "" || err == nil) {
				t.Fatal("invalid identity accepted")
			}
		})
	}
}
