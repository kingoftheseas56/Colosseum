package account

import (
	"context"
	"crypto/rand"
	"errors"
	"fmt"
	"strings"
	"time"
)

const googleChallengeLifetime = 10 * time.Minute

func IsGoogleDesktopPlatform(platform string) bool {
	return platform == "windows" || platform == "linux" || platform == "macos"
}

func (s *Service) StartGoogleChallenge(ctx context.Context, installID, purpose, platform, sourceKey string) (string, error) {
	if (purpose != "signup" && purpose != "signin" && purpose != "continue" && purpose != "set_password") ||
		(platform != "android" && !IsGoogleDesktopPlatform(platform)) ||
		ValidateDeviceIdentity(installID, "Google sign-in", platform) != nil {
		return "", ErrInvalidCredentials
	}
	if err := s.rateLimiter.Allow(ctx, "google_challenge_source",
		[]string{normalizedSourceKey(sourceKey)}, signInWindow, signInLimit); err != nil {
		return "", err
	}

	nonce, err := GenerateToken()
	if err != nil {
		return "", err
	}
	now := s.clock.Now()
	if _, err := s.pool.Exec(ctx, `
        WITH expired AS (
            DELETE FROM google_auth_challenges WHERE expires_at <= $1
        )
        INSERT INTO google_auth_challenges(nonce_hash, device_install_id, purpose, platform, expires_at)
        VALUES ($2, $3::uuid, $4, $5, $6)
    `, now, TokenHash(nonce), installID, purpose, platform, now.Add(googleChallengeLifetime)); err != nil {
		return "", fmt.Errorf("create Google challenge: %w", err)
	}
	return nonce, nil
}

func (s *Service) ConsumeGoogleChallenge(ctx context.Context, nonce, installID, purpose, platform string) error {
	if len(nonce) != 43 ||
		ValidateDeviceIdentity(installID, "Google sign-in", platform) != nil {
		return ErrInvalidCredentials
	}
	tag, err := s.pool.Exec(ctx, `
        DELETE FROM google_auth_challenges
        WHERE nonce_hash = $1 AND device_install_id = $2::uuid
            AND purpose = $3 AND platform = $4 AND expires_at > $5
    `, TokenHash(nonce), installID, purpose, platform, s.clock.Now())
	if err != nil {
		return fmt.Errorf("consume Google challenge: %w", err)
	}
	if tag.RowsAffected() != 1 {
		return ErrInvalidCredentials
	}
	return nil
}

// ContinueGoogle signs in an existing Google subject or enrolls it in a new
// account. The boolean tells the client to run its first-account profile adoption.
func (s *Service) ContinueGoogle(ctx context.Context, subject string, input SignInInput, supportsUnselectedUsername bool) (SignInResult, bool, error) {
	return s.continueWithProvider(ctx, subject, providerIdentity{googleSubject: subject},
		input, supportsUnselectedUsername)
}

func (s *Service) continueWithProvider(ctx context.Context, subject string, provider providerIdentity,
	input SignInInput, supportsUnselectedUsername bool) (SignInResult, bool, error) {
	if err := s.allowProviderSignIn(ctx, subject, input); err != nil {
		return SignInResult{}, false, err
	}
	result, found, err := s.findAndSignInProvider(ctx, provider, input, supportsUnselectedUsername)
	if found || err != nil {
		return result, false, err
	}

	if !supportsUnselectedUsername {
		return SignInResult{}, false, ErrGoogleUpdateRequired
	}

	create := CreateAccountInput{
		DeviceInstallID: input.DeviceInstallID, DeviceLabel: input.DeviceLabel,
		Platform: input.Platform, SourceKey: input.SourceKey,
	}
	for range 3 {
		create.Username = "user_" + strings.ToLower(rand.Text()[:19])
		created, err := s.createAccount(ctx, create, provider, true)
		if err == nil {
			return SignInResult{Status: "signed_in", Session: &created.Session}, true, nil
		}
		if errors.Is(err, ErrUsernameUnavailable) {
			continue
		}
		var rateLimit *RateLimitError
		if errors.Is(err, ErrGoogleAccountExists) || errors.Is(err, ErrMicrosoftAccountExists) || errors.As(err, &rateLimit) {
			// A concurrent registration may have committed while we were trying
			// to create the account. Keep the original sign-in rate reservation.
			result, found, lookupErr := s.findAndSignInProvider(ctx, provider, input, supportsUnselectedUsername)
			if found || lookupErr != nil {
				return result, false, lookupErr
			}
		}
		return SignInResult{}, false, err
	}
	return SignInResult{}, false, errors.New("could not allocate a provider account reservation")
}

func validProviderSubject(subject string) bool {
	if len(subject) == 0 || len(subject) > 255 {
		return false
	}
	for i := range len(subject) {
		if subject[i] < 0x21 || subject[i] > 0x7e {
			return false
		}
	}
	return true
}

func (s *Service) SetGooglePassword(ctx context.Context, auth AuthenticatedSession, subject, newPassword string) error {
	return s.setProviderPassword(ctx, auth, subject, newPassword, false)
}

func (s *Service) setProviderPassword(ctx context.Context, auth AuthenticatedSession, subject, newPassword string, microsoft bool) error {
	if !validProviderSubject(subject) {
		return ErrInvalidCredentials
	}
	bucket := "google_password_setup"
	if microsoft {
		bucket = "microsoft_password_setup"
	}
	if err := s.rateLimiter.Allow(ctx, bucket,
		[]string{auth.Account.ID, auth.Device.ID}, reauthWindow, reauthLimit); err != nil {
		return err
	}
	if auth.Account.DisplayUsername == "" {
		return ErrUsernameRequired
	}
	password, err := s.passwordPolicy.Validate(newPassword, auth.Account.CanonicalUsername)
	if err != nil {
		return err
	}
	hash, err := s.passwordHasher.Hash(password)
	if err != nil {
		return fmt.Errorf("hash provider account password: %w", err)
	}
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback(ctx) }()
	now := s.clock.Now()
	tag, err := tx.Exec(ctx, `
        UPDATE accounts AS a
        SET password_hash = $4, updated_at = $5
        WHERE a.id = $1::uuid AND a.password_hash = ''
            AND (CASE WHEN $8::boolean THEN a.microsoft_subject ELSE a.google_subject END) = $2
            AND a.display_username <> ''
            AND a.canonical_username = $3
            AND EXISTS (
                SELECT 1 FROM sessions AS active
                JOIN devices AS device ON device.id = active.device_id
                WHERE active.id = $6::uuid AND active.account_id = a.id
                    AND device.id = $7::uuid AND device.trusted
                    AND active.revoked_at IS NULL AND device.revoked_at IS NULL
                    AND active.access_expires_at > $5
            )
    `, auth.Account.ID, subject, auth.Account.CanonicalUsername, hash, now, auth.SessionID, auth.Device.ID, microsoft)
	if err != nil {
		return fmt.Errorf("set provider account password: %w", err)
	}
	if tag.RowsAffected() != 1 {
		return ErrInvalidCredentials
	}
	if err := recordSecurityEventTx(ctx, tx, auth.Account.ID, "password_added", auth.Device.ID, now, nil); err != nil {
		return err
	}
	return tx.Commit(ctx)
}
