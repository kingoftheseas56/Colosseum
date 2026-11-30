package account

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
)

const microsoftAttemptLifetime = 5 * time.Minute

type MicrosoftBrowserAttempt struct {
	State        string
	PollToken    string
	Nonce        string
	CodeVerifier string
}

func (s *Service) StartMicrosoftAttempt(ctx context.Context, input SignInInput, codeVerifier, sessionID string) (MicrosoftBrowserAttempt, error) {
	if (input.Platform != "android" && input.Platform != "windows") ||
		ValidateDeviceIdentity(input.DeviceInstallID, input.DeviceLabel, input.Platform) != nil {
		return MicrosoftBrowserAttempt{}, ErrInvalidCredentials
	}
	if err := s.rateLimiter.Allow(ctx, "microsoft_challenge_source", []string{normalizedSourceKey(input.SourceKey)}, signInWindow, signInLimit); err != nil {
		return MicrosoftBrowserAttempt{}, err
	}
	state, err := GenerateToken()
	if err != nil {
		return MicrosoftBrowserAttempt{}, err
	}
	poll, err := GenerateToken()
	if err != nil {
		return MicrosoftBrowserAttempt{}, err
	}
	nonce, err := GenerateToken()
	if err != nil {
		return MicrosoftBrowserAttempt{}, err
	}
	now := s.clock.Now()
	if _, err := s.pool.Exec(ctx, `
        WITH expired AS (
            DELETE FROM microsoft_auth_attempts WHERE expires_at <= $1
        )
        INSERT INTO microsoft_auth_attempts(
            state_hash, poll_hash, device_install_id, device_label, platform,
            nonce, code_verifier, callback_claimed, expires_at, session_id
        )
        VALUES ($2, $3, $4::uuid, $5, $6, $7, $8, false, $9, NULLIF($10, '')::uuid)
    `, now, TokenHash(state), TokenHash(poll), input.DeviceInstallID, input.DeviceLabel,
		input.Platform, nonce, codeVerifier, now.Add(microsoftAttemptLifetime), sessionID); err != nil {
		return MicrosoftBrowserAttempt{}, fmt.Errorf("store Microsoft sign-in attempt: %w", err)
	}
	return MicrosoftBrowserAttempt{State: state, PollToken: poll, Nonce: nonce, CodeVerifier: codeVerifier}, nil
}

// ClaimMicrosoftCallback allows only one exchange for a browser state. The
// browser never receives the separate token that releases the app session.
func (s *Service) ClaimMicrosoftCallback(ctx context.Context, state string) (string, string, error) {
	if len(state) != 43 {
		return "", "", ErrInvalidCredentials
	}
	var nonce, verifier string
	err := s.pool.QueryRow(ctx, `
        UPDATE microsoft_auth_attempts SET callback_claimed = true
        WHERE state_hash = $1 AND NOT callback_claimed AND expires_at > $2
        RETURNING nonce, code_verifier
    `, TokenHash(state), s.clock.Now()).Scan(&nonce, &verifier)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", "", ErrInvalidCredentials
	}
	return nonce, verifier, err
}

// An empty subject is a completed browser failure. NULL remains pending.
func (s *Service) FinishMicrosoftCallback(ctx context.Context, state, subject string) error {
	tag, err := s.pool.Exec(ctx, `
        UPDATE microsoft_auth_attempts SET subject = $2, nonce = '', code_verifier = ''
        WHERE state_hash = $1 AND callback_claimed AND subject IS NULL AND expires_at > $3
    `, TokenHash(state), subject, s.clock.Now())
	if err != nil {
		return err
	}
	if tag.RowsAffected() != 1 {
		return ErrInvalidCredentials
	}
	return nil
}

func (s *Service) ContinueMicrosoft(ctx context.Context, poll, installID, sourceKey string) (SignInResult, bool, bool, error) {
	subject, input, pending, err := s.consumeMicrosoftAttempt(ctx, poll, installID, "", sourceKey)
	if pending || err != nil {
		return SignInResult{}, false, pending, err
	}
	result, created, err := s.continueWithProvider(ctx, subject, providerIdentity{microsoftSubject: subject}, input, true)
	return result, created, false, err
}

func (s *Service) FinishMicrosoftPassword(ctx context.Context, auth AuthenticatedSession, poll, password string) (bool, error) {
	subject, _, pending, err := s.consumeMicrosoftAttempt(ctx, poll, auth.Device.InstallID, auth.SessionID, "")
	if pending || err != nil {
		return pending, err
	}
	return false, s.setProviderPassword(ctx, auth, subject, password, true)
}

func (s *Service) MicrosoftPasswordReady(ctx context.Context, auth AuthenticatedSession, poll string) (bool, error) {
	if len(poll) != 43 {
		return false, ErrInvalidCredentials
	}
	var completed, valid bool
	err := s.pool.QueryRow(ctx, `
        SELECT subject IS NOT NULL, COALESCE(subject, '') <> ''
        FROM microsoft_auth_attempts
        WHERE poll_hash = $1 AND device_install_id = $2::uuid
            AND session_id = $3::uuid AND expires_at > $4
    `, TokenHash(poll), auth.Device.InstallID, auth.SessionID, s.clock.Now()).Scan(&completed, &valid)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && completed && !valid) {
		return false, ErrInvalidCredentials
	}
	return valid, err
}

func (s *Service) consumeMicrosoftAttempt(ctx context.Context, poll, installID, sessionID, sourceKey string) (string, SignInInput, bool, error) {
	if len(poll) != 43 || ValidateDeviceIdentity(installID, "Microsoft sign-in", "windows") != nil {
		return "", SignInInput{}, false, ErrInvalidCredentials
	}
	now := s.clock.Now()
	pollHash := TokenHash(poll)
	var subject string
	input := SignInInput{DeviceInstallID: installID, SourceKey: sourceKey}
	err := s.pool.QueryRow(ctx, `
        DELETE FROM microsoft_auth_attempts
        WHERE poll_hash = $1 AND device_install_id = $2::uuid
            AND expires_at > $3 AND subject IS NOT NULL
            AND session_id IS NOT DISTINCT FROM NULLIF($4, '')::uuid
        RETURNING subject, device_label, platform
    `, pollHash, installID, now, sessionID).Scan(&subject, &input.DeviceLabel, &input.Platform)
	if errors.Is(err, pgx.ErrNoRows) {
		var pending bool
		if err := s.pool.QueryRow(ctx, `
            SELECT EXISTS (
                SELECT 1 FROM microsoft_auth_attempts WHERE poll_hash = $1
                    AND device_install_id = $2::uuid AND expires_at > $3
                    AND session_id IS NOT DISTINCT FROM NULLIF($4, '')::uuid
            )
        `, pollHash, installID, now, sessionID).Scan(&pending); err != nil {
			return "", SignInInput{}, false, err
		}
		if pending {
			return "", SignInInput{}, true, nil
		}
		return "", SignInInput{}, false, ErrInvalidCredentials
	}
	if err != nil {
		return "", SignInInput{}, false, err
	}
	return subject, input, false, nil
}
