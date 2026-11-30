package httpserver

import (
	"context"
	"crypto/subtle"
	"errors"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/coreos/go-oidc/v3/oidc"
	"golang.org/x/oauth2"

	"github.com/kingoftheseas56/Colosseum-Account-Service/internal/account"
)

const (
	googleIssuer   = "https://accounts.google.com"
	googleKeysURL  = "https://www.googleapis.com/oauth2/v3/certs"
	googleTokenURL = "https://oauth2.googleapis.com/token"
)

var googlePKCEVerifier = regexp.MustCompile("^[A-Za-z0-9._~-]{43,128}$")

type GoogleIdentity struct {
	androidClientID string
	desktopClientID string
	desktopSecret   string
	androidVerifier *oidc.IDTokenVerifier
	desktopVerifier *oidc.IDTokenVerifier
}

func NewGoogleIdentity(ctx context.Context, androidID, desktopID, desktopSecret string) *GoogleIdentity {
	keys := oidc.NewRemoteKeySet(ctx, googleKeysURL)
	google := &GoogleIdentity{}
	if androidID != "" {
		google.androidClientID = androidID
		google.androidVerifier = oidc.NewVerifier(googleIssuer, keys, &oidc.Config{ClientID: androidID})
	}
	if desktopID != "" {
		google.desktopClientID = desktopID
		google.desktopSecret = desktopSecret
		google.desktopVerifier = oidc.NewVerifier(googleIssuer, keys, &oidc.Config{ClientID: desktopID})
	}
	return google
}

func (g *GoogleIdentity) clientID(platform string) string {
	if g == nil {
		return ""
	}
	platform = strings.ToLower(platform)
	switch {
	case platform == "android":
		return g.androidClientID
	case account.IsGoogleDesktopPlatform(platform):
		return g.desktopClientID
	}
	return ""
}

type googleChallengeRequest struct {
	DeviceInstallID string `json:"device_install_id"`
	Platform        string `json:"platform"`
	Purpose         string `json:"purpose"`
}

type googleProofRequest struct {
	googleChallengeRequest
	Nonce                      string `json:"nonce"`
	IDToken                    string `json:"id_token"`
	Code                       string `json:"code"`
	CodeVerifier               string `json:"code_verifier"`
	RedirectURI                string `json:"redirect_uri"`
	Username                   string `json:"username"`
	DeviceLabel                string `json:"device_label"`
	NewPassword                string `json:"new_password"`
	SupportsUnselectedUsername bool   `json:"supports_unselected_username"`
}

type googleProofFailure struct {
	stage      string
	oauthError string
}

func (failure googleProofFailure) Error() string {
	if failure.oauthError != "" {
		return failure.stage + ": " + failure.oauthError
	}
	return failure.stage
}

func (googleProofFailure) Unwrap() error {
	return account.ErrInvalidCredentials
}

func googleCodeExchangeFailure(err error) googleProofFailure {
	failure := googleProofFailure{stage: "code_exchange"}
	var upstream *oauth2.RetrieveError
	if errors.As(err, &upstream) {
		// Provider descriptions and response bodies can disclose credentials.
		switch upstream.ErrorCode {
		case "invalid_request", "invalid_client", "invalid_grant", "unauthorized_client",
			"unsupported_grant_type", "invalid_scope":
			failure.oauthError = upstream.ErrorCode
		}
	}
	return failure
}

func (g *GoogleIdentity) verify(ctx context.Context, proof googleProofRequest) (string, error) {
	ctx, cancel := context.WithTimeout(ctx, 12*time.Second)
	defer cancel()

	var verifier *oidc.IDTokenVerifier
	rawIDToken := proof.IDToken
	switch {
	case proof.Platform == "android":
		if proof.Code != "" || proof.CodeVerifier != "" || proof.RedirectURI != "" {
			return "", googleProofFailure{stage: "malformed_proof"}
		}
		verifier = g.androidVerifier
	case account.IsGoogleDesktopPlatform(proof.Platform):
		if rawIDToken != "" || proof.Code == "" || len(proof.Code) > 2048 ||
			!googlePKCEVerifier.MatchString(proof.CodeVerifier) || !validGoogleLoopbackRedirect(proof.RedirectURI) {
			return "", googleProofFailure{stage: "malformed_proof"}
		}
		verifier = g.desktopVerifier
		config := oauth2.Config{
			ClientID: g.desktopClientID, ClientSecret: g.desktopSecret,
			RedirectURL: proof.RedirectURI,
			Endpoint:    oauth2.Endpoint{TokenURL: googleTokenURL, AuthStyle: oauth2.AuthStyleInParams},
		}
		token, err := config.Exchange(ctx, proof.Code, oauth2.VerifierOption(proof.CodeVerifier))
		if err != nil {
			return "", googleCodeExchangeFailure(err)
		}
		rawIDToken, _ = token.Extra("id_token").(string)
	}
	if rawIDToken == "" {
		return "", googleProofFailure{stage: "missing_id_token"}
	}
	if verifier == nil || len(rawIDToken) > 8192 {
		return "", googleProofFailure{stage: "token_validation"}
	}
	token, err := verifier.Verify(ctx, rawIDToken)
	if err != nil || len(token.Audience) != 1 {
		return "", googleProofFailure{stage: "token_validation"}
	}
	if token.Nonce == "" || subtle.ConstantTimeCompare([]byte(token.Nonce), []byte(proof.Nonce)) != 1 {
		return "", googleProofFailure{stage: "nonce_mismatch"}
	}
	return token.Subject, nil
}

func validGoogleLoopbackRedirect(raw string) bool {
	redirect, err := url.Parse(raw)
	if err != nil || redirect.Scheme != "http" || redirect.Hostname() != "127.0.0.1" ||
		redirect.User != nil || redirect.Path != "/colosseum/google/callback" ||
		redirect.RawQuery != "" || redirect.Fragment != "" {
		return false
	}
	port, err := strconv.ParseUint(redirect.Port(), 10, 16)
	return err == nil && port != 0 && raw == "http://127.0.0.1:"+strconv.FormatUint(port, 10)+"/colosseum/google/callback"
}

func (h *Handler) googleAvailable(w http.ResponseWriter, r *http.Request) {
	available := h.google.clientID(r.URL.Query().Get("platform")) != ""
	writeJSON(w, http.StatusOK, map[string]bool{
		"available": available, "continue_available": available,
		"supports_unselected_username": available,
	})
}

func (h *Handler) startGoogle(w http.ResponseWriter, r *http.Request) {
	var request googleChallengeRequest
	if err := decodeJSON(w, r, &request); err != nil {
		WriteAPIError(w, http.StatusBadRequest, "invalid_request", "The request body is invalid.")
		return
	}
	clientID := h.google.clientID(request.Platform)
	if clientID == "" {
		WriteAPIError(w, http.StatusServiceUnavailable, "service_unavailable", "Google sign-in is unavailable.")
		return
	}
	nonce, err := h.accounts.StartGoogleChallenge(r.Context(), request.DeviceInstallID, request.Purpose, strings.ToLower(request.Platform), clientNetworkKey(r))
	if err != nil {
		h.writeAccountError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"nonce": nonce, "client_id": clientID})
}

func (h *Handler) readGoogleProof(w http.ResponseWriter, r *http.Request, protected bool) (googleProofRequest, string, bool) {
	var proof googleProofRequest
	if err := decodeJSON(w, r, &proof); err != nil ||
		(protected && proof.Purpose != "set_password") ||
		(!protected && proof.Purpose != "signup" && proof.Purpose != "signin" && proof.Purpose != "continue") {
		WriteAPIError(w, http.StatusBadRequest, "invalid_request", "The request body is invalid.")
		return googleProofRequest{}, "", false
	}
	if h.google.clientID(proof.Platform) == "" {
		WriteAPIError(w, http.StatusServiceUnavailable, "service_unavailable", "Google sign-in is unavailable.")
		return googleProofRequest{}, "", false
	}
	proof.Platform = strings.ToLower(proof.Platform)
	if err := h.accounts.ConsumeGoogleChallenge(r.Context(), proof.Nonce, proof.DeviceInstallID, proof.Purpose, proof.Platform); err != nil {
		h.writeAccountError(w, err)
		return googleProofRequest{}, "", false
	}
	subject, err := h.google.verify(r.Context(), proof)
	if err != nil {
		var failure googleProofFailure
		if errors.As(err, &failure) {
			h.logger.Warn("Google proof verification failed",
				"request_id", w.Header().Get("X-Request-ID"),
				"stage", failure.stage,
				"oauth_error", failure.oauthError,
			)
		}
		WriteAPIError(w, http.StatusUnauthorized, "google_verification_failed", "Google sign-in could not be verified. Please try again.")
		return googleProofRequest{}, "", false
	}
	return proof, subject, true
}

func (h *Handler) finishGoogle(w http.ResponseWriter, r *http.Request) {
	proof, subject, ok := h.readGoogleProof(w, r, false)
	if !ok {
		return
	}
	sourceKey := clientNetworkKey(r)
	if proof.Purpose == "signup" {
		result, err := h.accounts.CreateGoogleAccount(r.Context(), subject, account.CreateAccountInput{
			Username: proof.Username, DeviceInstallID: proof.DeviceInstallID,
			DeviceLabel: proof.DeviceLabel, Platform: proof.Platform, SourceKey: sourceKey,
		})
		if errors.Is(err, account.ErrGoogleAccountExists) {
			WriteAPIError(w, http.StatusConflict, "google_account_exists", "This Google account is already registered. Sign in instead.")
			return
		}
		if err != nil {
			h.writeAccountError(w, err)
			return
		}
		writeJSON(w, http.StatusCreated, map[string]any{
			"session": encodeSession(result.Session), "recovery_key": result.RecoveryKey,
		})
		return
	}
	input := account.SignInInput{
		DeviceInstallID: proof.DeviceInstallID, DeviceLabel: proof.DeviceLabel,
		Platform: proof.Platform, SourceKey: sourceKey,
	}
	var result account.SignInResult
	var err error
	status := http.StatusOK
	if proof.Purpose == "continue" {
		var created bool
		result, created, err = h.accounts.ContinueGoogle(r.Context(), subject, input, proof.SupportsUnselectedUsername)
		if created {
			status = http.StatusCreated
		}
	} else {
		result, err = h.accounts.SignInGoogle(r.Context(), subject, input)
	}
	if proof.Purpose == "signin" && errors.Is(err, account.ErrInvalidCredentials) {
		WriteAPIError(w, http.StatusUnauthorized, "google_account_missing", "There is no Colosseum account for this Google sign-in. Create one first.")
		return
	}
	if err != nil {
		h.writeAccountError(w, err)
		return
	}
	if result.Session != nil {
		writeJSON(w, status, map[string]any{"status": result.Status, "session": encodeSession(*result.Session)})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"status": result.Status, "challenge_token": result.ChallengeToken,
		"challenge_expires_at": result.ChallengeExpiresAt.UTC().Format(time.RFC3339Nano),
	})
}

func (h *Handler) setGooglePassword(w http.ResponseWriter, r *http.Request) {
	proof, subject, ok := h.readGoogleProof(w, r, true)
	if !ok {
		return
	}
	auth := authenticated(r)
	if !strings.EqualFold(auth.Device.InstallID, proof.DeviceInstallID) {
		h.writeAccountError(w, account.ErrInvalidCredentials)
		return
	}
	if err := h.accounts.SetGooglePassword(r.Context(), auth, subject, proof.NewPassword); err != nil {
		h.writeAccountError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
