package account

import (
	"context"
	"fmt"
	"time"
)

const googleChallengeLifetime = 10 * time.Minute

func (s *Service) StartGoogleChallenge(ctx context.Context, installID, purpose, platform, sourceKey string) (string, error) {
	if (purpose != "signup" && purpose != "signin" && purpose != "set_password") ||
		(platform != "android" && platform != "windows") ||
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

func validGoogleSubject(subject string) bool {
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
	if !validGoogleSubject(subject) {
		return ErrInvalidCredentials
	}
	if err := s.rateLimiter.Allow(ctx, "google_password_setup",
		[]string{auth.Account.ID, auth.Device.ID}, reauthWindow, reauthLimit); err != nil {
		return err
	}
	password, err := s.passwordPolicy.Validate(newPassword, auth.Account.CanonicalUsername)
	if err != nil {
		return err
	}
	hash, err := s.passwordHasher.Hash(password)
	if err != nil {
		return fmt.Errorf("hash Google account password: %w", err)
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
        WHERE a.id = $1::uuid AND a.google_subject = $2 AND a.password_hash = ''
            AND a.canonical_username = $3
            AND EXISTS (
                SELECT 1 FROM sessions AS active
                JOIN devices AS device ON device.id = active.device_id
                WHERE active.id = $6::uuid AND active.account_id = a.id
                    AND device.id = $7::uuid AND device.trusted
                    AND active.revoked_at IS NULL AND device.revoked_at IS NULL
                    AND active.access_expires_at > $5
            )
    `, auth.Account.ID, subject, auth.Account.CanonicalUsername, hash, now, auth.SessionID, auth.Device.ID)
	if err != nil {
		return fmt.Errorf("set Google account password: %w", err)
	}
	if tag.RowsAffected() != 1 {
		return ErrInvalidCredentials
	}
	if err := recordSecurityEventTx(ctx, tx, auth.Account.ID, "password_added", auth.Device.ID, now, nil); err != nil {
		return err
	}
	return tx.Commit(ctx)
}
