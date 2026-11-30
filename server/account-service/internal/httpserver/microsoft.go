package httpserver

import (
	"context"
	"crypto/subtle"
	"errors"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/coreos/go-oidc/v3/oidc"
	"golang.org/x/oauth2"

	"github.com/kingoftheseas56/Colosseum-Account-Service/internal/account"
)

const (
	microsoftConsumerTenant    = "9188040d-6c67-4c5b-b112-36a304b66dad"
	microsoftConsumerIssuer    = "https://login.microsoftonline.com/" + microsoftConsumerTenant + "/v2.0"
	microsoftConsumerKeys      = "https://login.microsoftonline.com/consumers/discovery/v2.0/keys"
	microsoftConsumerAuthorize = "https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize"
	microsoftConsumerToken     = "https://login.microsoftonline.com/consumers/oauth2/v2.0/token"
	microsoftCallbackPath      = "/v1/microsoft/callback"
)

var errMicrosoftIdentity = errors.New("Microsoft account verification failed")

type MicrosoftIdentity struct {
	oauth    oauth2.Config
	verifier *oidc.IDTokenVerifier
}

func NewMicrosoftIdentity(ctx context.Context, clientID, clientSecret, callbackURL string) (*MicrosoftIdentity, error) {
	clientID = strings.TrimSpace(clientID)
	callbackURL = strings.TrimSpace(callbackURL)
	if clientID == "" && clientSecret == "" && callbackURL == "" {
		return nil, nil
	}
	if clientID == "" || strings.TrimSpace(clientSecret) == "" {
		return nil, errors.New("Microsoft sign-in requires a client ID and secret")
	}
	callback, err := url.Parse(callbackURL)
	if err != nil || callback.Scheme != "https" || callback.Hostname() == "" ||
		callback.User != nil || callback.EscapedPath() != microsoftCallbackPath ||
		callback.ForceQuery || callback.RawQuery != "" || callback.Fragment != "" {
		return nil, errors.New("Microsoft sign-in requires an HTTPS callback at " + microsoftCallbackPath)
	}
	keys := oidc.NewRemoteKeySet(ctx, microsoftConsumerKeys)
	return &MicrosoftIdentity{
		oauth: oauth2.Config{
			ClientID:     clientID,
			ClientSecret: clientSecret,
			RedirectURL:  callbackURL,
			Scopes:       []string{oidc.ScopeOpenID},
			Endpoint: oauth2.Endpoint{
				AuthURL:   microsoftConsumerAuthorize,
				TokenURL:  microsoftConsumerToken,
				AuthStyle: oauth2.AuthStyleInParams,
			},
		},
		verifier: oidc.NewVerifier(microsoftConsumerIssuer, keys, &oidc.Config{
			ClientID:             clientID,
			SupportedSigningAlgs: []string{oidc.RS256},
		}),
	}, nil
}

func (m *MicrosoftIdentity) authorizationURL(state, nonce, verifier string) string {
	return m.oauth.AuthCodeURL(state, oauth2.S256ChallengeOption(verifier),
		oauth2.SetAuthURLParam("nonce", nonce), oauth2.SetAuthURLParam("response_mode", "form_post"))
}

func (m *MicrosoftIdentity) exchange(ctx context.Context, code, verifier, nonce string) (string, error) {
	token, err := m.oauth.Exchange(ctx, code, oauth2.VerifierOption(verifier))
	if err != nil {
		return "", errMicrosoftIdentity
	}
	raw, _ := token.Extra("id_token").(string)
	return m.subject(ctx, raw, nonce)
}

func (m *MicrosoftIdentity) subject(ctx context.Context, raw, nonce string) (string, error) {
	if raw == "" || len(raw) > 8192 || nonce == "" {
		return "", errMicrosoftIdentity
	}
	token, err := m.verifier.Verify(ctx, raw)
	if err != nil || token.Subject == "" || len(token.Subject) > 255 ||
		len(token.Audience) != 1 || subtle.ConstantTimeCompare([]byte(token.Nonce), []byte(nonce)) != 1 {
		return "", errMicrosoftIdentity
	}
	var claims struct {
		Tenant string `json:"tid"`
	}
	if err := token.Claims(&claims); err != nil || claims.Tenant != microsoftConsumerTenant {
		return "", errMicrosoftIdentity
	}
	return token.Subject, nil
}

func (h *Handler) microsoftAvailable(w http.ResponseWriter, r *http.Request) {
	platform := r.URL.Query().Get("platform")
	writeJSON(w, http.StatusOK, map[string]bool{
		"available": h.microsoft != nil && (platform == "windows" || platform == "android"),
	})
}

func (h *Handler) microsoftConfigured(w http.ResponseWriter) bool {
	if h.microsoft == nil {
		WriteAPIError(w, http.StatusServiceUnavailable, "microsoft_unavailable",
			"Microsoft sign-in is unavailable right now.")
		return false
	}
	return true
}

func (h *Handler) startMicrosoft(w http.ResponseWriter, r *http.Request) {
	if !h.microsoftConfigured(w) {
		return
	}
	var request struct {
		DeviceInstallID string `json:"device_install_id"`
		DeviceLabel     string `json:"device_label"`
		Platform        string `json:"platform"`
	}
	if err := decodeJSON(w, r, &request); err != nil {
		WriteAPIError(w, http.StatusBadRequest, "invalid_request", "The request body is invalid.")
		return
	}
	h.writeMicrosoftStart(w, r, account.SignInInput{
		DeviceInstallID: request.DeviceInstallID, DeviceLabel: request.DeviceLabel,
		Platform: request.Platform, SourceKey: clientNetworkKey(r),
	}, "")
}

func (h *Handler) startMicrosoftPassword(w http.ResponseWriter, r *http.Request) {
	if !h.microsoftConfigured(w) {
		return
	}
	auth := authenticated(r)
	if !auth.Account.MicrosoftPasswordRequired {
		h.writeAccountError(w, account.ErrInvalidCredentials)
		return
	}
	if auth.Account.DisplayUsername == "" {
		h.writeAccountError(w, account.ErrUsernameRequired)
		return
	}
	h.writeMicrosoftStart(w, r, account.SignInInput{
		DeviceInstallID: auth.Device.InstallID, DeviceLabel: auth.Device.Label,
		Platform: auth.Device.Platform, SourceKey: clientNetworkKey(r),
	}, auth.SessionID)
}

func (h *Handler) writeMicrosoftStart(w http.ResponseWriter, r *http.Request, input account.SignInInput, sessionID string) {
	attempt, err := h.accounts.StartMicrosoftAttempt(r.Context(), input, oauth2.GenerateVerifier(), sessionID)
	if err != nil {
		h.writeAccountError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{
		"authorization_url": h.microsoft.authorizationURL(attempt.State, attempt.Nonce, attempt.CodeVerifier),
		"poll_token":        attempt.PollToken,
	})
}

func (h *Handler) microsoftCallback(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Security-Policy", "default-src 'none'; frame-ancestors 'none'")
	if h.microsoft == nil {
		http.Error(w, "Microsoft sign-in is unavailable. Return to Colosseum.", http.StatusServiceUnavailable)
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, 16<<10)
	if err := r.ParseForm(); err != nil || len(r.PostForm["state"]) != 1 {
		http.Error(w, "This sign-in request is invalid. Return to Colosseum and try again.", http.StatusBadRequest)
		return
	}
	state := r.PostForm.Get("state")
	nonce, verifier, err := h.accounts.ClaimMicrosoftCallback(r.Context(), state)
	if err != nil {
		http.Error(w, "This sign-in request is no longer active. Return to Colosseum and try again.", http.StatusBadRequest)
		return
	}
	subject := ""
	code := r.PostForm.Get("code")
	if code != "" && len(r.PostForm["code"]) == 1 && r.PostForm.Get("error") == "" {
		ctx, cancel := context.WithTimeout(r.Context(), 12*time.Second)
		subject, err = h.microsoft.exchange(ctx, code, verifier, nonce)
		cancel()
		if err != nil {
			subject = ""
		}
	}
	if err := h.accounts.FinishMicrosoftCallback(r.Context(), state, subject); err != nil || subject == "" {
		http.Error(w, "Microsoft sign-in was not completed. Return to Colosseum to try again.", http.StatusBadRequest)
		return
	}
	w.Header().Set("Content-Type", "text/plain; charset=utf-8")
	_, _ = w.Write([]byte("Microsoft sign-in complete. You can close this tab and return to Colosseum."))
}

func (h *Handler) pollMicrosoft(w http.ResponseWriter, r *http.Request) {
	if !h.microsoftConfigured(w) {
		return
	}
	var request struct {
		PollToken       string `json:"poll_token"`
		DeviceInstallID string `json:"device_install_id"`
	}
	if err := decodeJSON(w, r, &request); err != nil {
		WriteAPIError(w, http.StatusBadRequest, "invalid_request", "The request body is invalid.")
		return
	}
	result, created, pending, err := h.accounts.ContinueMicrosoft(r.Context(), request.PollToken, request.DeviceInstallID, clientNetworkKey(r))
	if err != nil {
		if errors.Is(err, account.ErrInvalidCredentials) {
			WriteAPIError(w, http.StatusUnauthorized, "microsoft_incomplete",
				"Microsoft sign-in did not finish. Please try again.")
		} else {
			h.writeAccountError(w, err)
		}
		return
	}
	if pending {
		writeJSON(w, http.StatusAccepted, map[string]string{"status": "pending"})
		return
	}
	status := http.StatusOK
	if created {
		status = http.StatusCreated
	}
	if result.Session != nil {
		writeJSON(w, status, map[string]any{"status": result.Status, "session": encodeSession(*result.Session)})
		return
	}
	writeJSON(w, status, map[string]any{
		"status": result.Status, "challenge_token": result.ChallengeToken,
		"challenge_expires_at": result.ChallengeExpiresAt.UTC().Format(time.RFC3339Nano),
	})
}

func (h *Handler) pollMicrosoftPassword(w http.ResponseWriter, r *http.Request) {
	if !h.microsoftConfigured(w) {
		return
	}
	var request struct {
		PollToken   string `json:"poll_token"`
		NewPassword string `json:"new_password"`
	}
	if err := decodeJSON(w, r, &request); err != nil {
		WriteAPIError(w, http.StatusBadRequest, "invalid_request", "The request body is invalid.")
		return
	}
	if request.NewPassword == "" {
		ready, err := h.accounts.MicrosoftPasswordReady(r.Context(), authenticated(r), request.PollToken)
		if err != nil {
			h.writeAccountError(w, err)
		} else if ready {
			writeJSON(w, http.StatusOK, map[string]string{"status": "verified"})
		} else {
			writeJSON(w, http.StatusAccepted, map[string]string{"status": "pending"})
		}
		return
	}
	pending, err := h.accounts.FinishMicrosoftPassword(r.Context(), authenticated(r), request.PollToken, request.NewPassword)
	if err != nil {
		h.writeAccountError(w, err)
		return
	}
	if pending {
		writeJSON(w, http.StatusAccepted, map[string]string{"status": "pending"})
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
