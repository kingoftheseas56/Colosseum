package account

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"testing"
	"time"
)

func TestGoogleEnrollmentSignsInAndRecoversSameAccount(t *testing.T) {
	fixture := newServiceFixture(t)
	ctx := context.Background()
	const subject = "google-fixture-subject-1"
	const otherSubject = "google-fixture-subject-2"
	const username = "user_abcdefghijklmnopqrs"

	create := CreateAccountInput{
		Username: username, DeviceInstallID: deviceAInstall, DeviceLabel: "Android",
		Platform: "android", SourceKey: "192.0.2.1",
	}
	enrolled, err := fixture.service.CreateGoogleAccount(ctx, subject, create)
	if err != nil {
		t.Fatal(err)
	}
	if enrolled.RecoveryKey == "" || enrolled.Session.Account.ID == "" {
		t.Fatal("signup must issue a Colosseum session and recovery key")
	}

	secondDevice := SignInInput{
		DeviceInstallID: deviceBInstall, DeviceLabel: "Windows",
		Platform: "windows", SourceKey: "192.0.2.2",
	}
	signedIn, err := fixture.service.SignInGoogle(ctx, subject, secondDevice)
	if err != nil || signedIn.Session == nil {
		t.Fatalf("Google sign-in failed: %v", err)
	}
	if signedIn.Session.Account.ID != enrolled.Session.Account.ID {
		t.Fatal("Google sign-in ended up in a different account")
	}
	continued, created, err := fixture.service.ContinueGoogle(ctx, subject, secondDevice, false)
	if err != nil || created || continued.Session == nil || continued.Session.Account.ID != enrolled.Session.Account.ID ||
		continued.Session.Account.DisplayUsername != username {
		t.Fatalf("Google continuation changed a legacy account: created=%v, err=%v", created, err)
	}
	if _, err := fixture.service.SignInGoogle(ctx, otherSubject, secondDevice); !errors.Is(err, ErrInvalidCredentials) {
		t.Fatalf("sign-in via unregistered Google identity: got %v", err)
	}

	create.Username = "different_handle"
	if _, err := fixture.service.CreateGoogleAccount(ctx, subject, create); !errors.Is(err, ErrGoogleAccountExists) {
		t.Fatalf("second signup with the same Google identity: got %v", err)
	}

	secondDevice.Username = username
	secondDevice.Password = testPassword
	if _, err := fixture.service.SignIn(ctx, secondDevice); !errors.Is(err, ErrInvalidCredentials) {
		t.Fatalf("password sign-in before password recovery: got %v", err)
	}

	if _, err := fixture.service.RecoverPassword(ctx, RecoverPasswordInput{
		Username: username, RecoveryKey: enrolled.RecoveryKey,
		NewPassword: testPassword, SourceKey: secondDevice.SourceKey,
	}); err != nil {
		t.Fatalf("first-party recovery failed: %v", err)
	}
	recovered, err := fixture.service.SignIn(ctx, secondDevice)
	if err != nil || recovered.Session == nil || recovered.Session.Account.ID != enrolled.Session.Account.ID {
		t.Fatalf("first-party sign-in after recovery failed: %v", err)
	}
}

func TestGoogleChallengeBindsDeviceAndPurposeAndIsSingleUse(t *testing.T) {
	fixture := newServiceFixture(t)
	ctx := context.Background()
	const purpose = "continue"

	challenge, err := fixture.service.StartGoogleChallenge(ctx, deviceAInstall, purpose, "android", "192.0.2.8")
	if err != nil || len(challenge) != 43 {
		t.Fatalf("start Google proof challenge: %v", err)
	}
	for _, wrong := range [][3]string{
		{deviceBInstall, purpose, "android"},
		{deviceAInstall, "signin", "android"},
		{deviceAInstall, "set_password", "android"},
		{deviceAInstall, purpose, "windows"},
	} {
		if err := fixture.service.ConsumeGoogleChallenge(ctx, challenge, wrong[0], wrong[1], wrong[2]); !errors.Is(err, ErrInvalidCredentials) {
			t.Fatalf("challenge accepted with mismatched binding: %v", err)
		}
	}
	if err := fixture.service.ConsumeGoogleChallenge(ctx, challenge, deviceAInstall, purpose, "android"); err != nil {
		t.Fatal(err)
	}
	if err := fixture.service.ConsumeGoogleChallenge(ctx, challenge, deviceAInstall, purpose, "android"); !errors.Is(err, ErrInvalidCredentials) {
		t.Fatalf("challenge accepted twice: %v", err)
	}
}

func TestGoogleDesktopChallengeBindsPlatform(t *testing.T) {
	fixture := newServiceFixture(t)
	ctx := context.Background()
	const purpose = "continue"

	for _, platform := range []string{"linux", "macos"} {
		t.Run(platform, func(t *testing.T) {
			challenge, err := fixture.service.StartGoogleChallenge(ctx, deviceAInstall, purpose, platform, "192.0.2.8")
			if err != nil {
				t.Fatal(err)
			}
			if err := fixture.service.ConsumeGoogleChallenge(ctx, challenge, deviceAInstall, purpose, "windows"); !errors.Is(err, ErrInvalidCredentials) {
				t.Fatalf("challenge accepted for a different desktop platform: %v", err)
			}
			if err := fixture.service.ConsumeGoogleChallenge(ctx, challenge, deviceAInstall, purpose, platform); err != nil {
				t.Fatal(err)
			}
		})
	}
}

func TestGoogleContinueCreatesThenReturnsToTheSameAccount(t *testing.T) {
	fixture := newServiceFixture(t)
	ctx := context.Background()
	const subject = "fixture-google-continue"
	legacy := createFixtureAccount(t, fixture, "user_chosen_by_client")
	input := SignInInput{
		Username: legacy.Session.Account.DisplayUsername, Password: testPassword,
		DeviceInstallID: deviceAInstall, DeviceLabel: "Android",
		Platform: "android", SourceKey: "192.0.2.40",
	}
	if _, _, err := fixture.service.ContinueGoogle(ctx, subject, input, false); !errors.Is(err, ErrGoogleUpdateRequired) {
		t.Fatalf("older Continue client did not receive an update-required response before signup: %v", err)
	}

	first, created, err := fixture.service.ContinueGoogle(ctx, subject, input, true)
	if err != nil || !created || first.Status != "signed_in" || first.Session == nil {
		t.Fatalf("new subject did not create an active account: created=%v, status=%q, err=%v", created, first.Status, err)
	}
	account := first.Session.Account
	if account.DisplayUsername != "" || account.CanonicalUsername == "" || account.ID == legacy.Session.Account.ID {
		t.Fatal("new Google account must have a private reservation and an empty public handle")
	}
	if _, err := fixture.service.loadAuthAccountByCanonical(ctx, account.CanonicalUsername); !errors.Is(err, ErrInvalidCredentials) {
		t.Fatalf("private reservation was usable as a login or recovery name: %v", err)
	}
	if _, err := fixture.service.SignInGoogle(ctx, subject, input); !errors.Is(err, ErrGoogleUpdateRequired) {
		t.Fatalf("older Google sign-in did not guard against an unnamed account: %v", err)
	}
	if _, _, err := fixture.service.ContinueGoogle(ctx, subject, input, false); !errors.Is(err, ErrGoogleUpdateRequired) {
		t.Fatalf("older Continue client did not guard against an unnamed account: %v", err)
	}
	if !account.GooglePasswordRequired {
		t.Fatal("Google continuation must leave the account passwordless")
	}
	auth, err := fixture.service.AuthenticateAccessToken(ctx, first.Session.AccessToken)
	if err != nil {
		t.Fatal(err)
	}
	if err := fixture.service.SetGooglePassword(ctx, auth, subject, testPassword); !errors.Is(err, ErrUsernameRequired) {
		t.Fatalf("unnamed account could set up password auth: %v", err)
	}
	exported, err := fixture.service.ExportAccount(ctx, auth, ExportAccountInput{})
	if err != nil {
		t.Fatal(err)
	}
	payload, err := json.Marshal(exported)
	if err != nil || strings.Contains(string(payload), account.CanonicalUsername) ||
		!strings.Contains(string(payload), `"username":""`) {
		t.Fatalf("export did not preserve the empty public username: %v", err)
	}

	const renamedUsername = "renamed_google_account"
	selected, err := fixture.service.RenameUsername(ctx, auth, RenameUsernameInput{NewUsername: renamedUsername})
	if err != nil || selected.ID != account.ID || selected.DisplayUsername != renamedUsername {
		t.Fatalf("choosing a username did not preserve the account: %v", err)
	}
	if _, err := fixture.service.SetNewDeviceProtection(ctx, auth, true); err != nil {
		t.Fatal(err)
	}
	second, created, err := fixture.service.ContinueGoogle(ctx, subject, input, false)
	if err != nil || created || second.Session == nil || second.Session.Account.ID != account.ID ||
		second.Session.Account.DisplayUsername != renamedUsername {
		t.Fatalf("repeat continuation failed to resume the same renamed account: created=%v, err=%v", created, err)
	}
	auth, err = fixture.service.AuthenticateAccessToken(ctx, second.Session.AccessToken)
	if err != nil {
		t.Fatal(err)
	}
	input.DeviceInstallID = deviceBInstall
	input.DeviceLabel = "Windows"
	input.Platform = "windows"
	challenge, created, err := fixture.service.ContinueGoogle(ctx, subject, input, true)
	if err != nil || created || challenge.Status != "approval_required" || challenge.Session != nil || challenge.ChallengeToken == "" {
		t.Fatalf("unrecognized device bypassed the approval flow: created=%v, status=%q, err=%v", created, challenge.Status, err)
	}
	input.DeviceLabel = ""
	if _, _, err := fixture.service.ContinueGoogle(ctx, "invalid-device-subject", input, true); !errors.Is(err, ErrInvalidCredentials) {
		t.Fatalf("invalid device was accepted for a new Google subject: %v", err)
	}
	if err := fixture.service.SetGooglePassword(ctx, auth, subject, testPassword); err != nil {
		t.Fatalf("optional password setup failed: %v", err)
	}
	if key, err := fixture.service.ReplaceRecoveryKey(ctx, auth, ReplaceRecoveryKeyInput{CurrentPassword: testPassword}); err != nil || key.RecoveryKey == "" {
		t.Fatalf("optional recovery key generation failed: %v", err)
	}
}

func TestGoogleContinueReusesConcurrentCreationAtSourceLimit(t *testing.T) {
	fixture := newServiceFixture(t)
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	const subject = "concurrent-google-continue"
	input := SignInInput{
		DeviceInstallID: deviceAInstall, DeviceLabel: "Android",
		Platform: "android", SourceKey: "192.0.2.41",
	}
	if _, _, err := fixture.service.ContinueGoogle(ctx, "other-google-subject", input, true); err != nil {
		t.Fatal(err)
	}

	type outcome struct {
		result  SignInResult
		created bool
		err     error
	}
	const attempts = 4
	start := make(chan struct{})
	outcomes := make(chan outcome, attempts)
	for range attempts {
		go func() {
			<-start
			result, created, err := fixture.service.ContinueGoogle(ctx, subject, input, true)
			outcomes <- outcome{result, created, err}
		}()
	}
	close(start)
	var accountID string
	createdCount := 0
	for range attempts {
		got := <-outcomes
		if got.err != nil || got.result.Session == nil {
			t.Errorf("concurrent continuation did not receive a session: %v", got.err)
			continue
		}
		if got.created {
			createdCount++
		}
		if accountID == "" {
			accountID = got.result.Session.Account.ID
		}
		if got.result.Session.Account.ID != accountID {
			t.Fatal("concurrent requests received sessions for different accounts")
		}
	}
	if createdCount != 1 {
		t.Fatalf("created %d accounts, expected exactly one", createdCount)
	}
	if _, _, err := fixture.service.ContinueGoogle(ctx, "rate-limited-google-subject", input, true); err == nil {
		t.Fatal("new subject bypassed registration limit")
	} else {
		var limit *RateLimitError
		if !errors.As(err, &limit) || limit.Scope != "create_success_source" {
			t.Fatalf("wrong rate limit for new subject: %v", err)
		}
	}
}

func TestGoogleEnrolledUserCanSetOnePasswordWithMatchingGoogleIdentity(t *testing.T) {
	fixture := newServiceFixture(t)
	ctx := context.Background()
	const subject = "fixture-google-password"
	signup := CreateAccountInput{
		Username: "google_password", DeviceInstallID: deviceAInstall,
		DeviceLabel: "Android", Platform: "android", SourceKey: "192.0.2.4",
	}
	created, err := fixture.service.CreateGoogleAccount(ctx, subject, signup)
	if err != nil {
		t.Fatal(err)
	}
	auth, err := fixture.service.AuthenticateAccessToken(ctx, created.Session.AccessToken)
	if err != nil || !auth.Account.GooglePasswordRequired {
		t.Fatalf("expected a passwordless account: %v", err)
	}
	if err := fixture.service.SetGooglePassword(ctx, auth, "other-google-account", testPassword); !errors.Is(err, ErrInvalidCredentials) {
		t.Fatalf("an unrelated Google account could set the password: %v", err)
	}
	if err := fixture.service.SetGooglePassword(ctx, auth, subject, testPassword); err != nil {
		t.Fatal(err)
	}
	if err := fixture.service.SetGooglePassword(ctx, auth, subject, secondPassword); !errors.Is(err, ErrInvalidCredentials) {
		t.Fatalf("Google password setup could overwrite an existing password: %v", err)
	}
	passwordSignIn, err := fixture.service.SignIn(ctx, SignInInput{
		Username: signup.Username, Password: testPassword, DeviceInstallID: deviceBInstall,
		DeviceLabel: "Windows", Platform: "windows", SourceKey: "192.0.2.5",
	})
	if err != nil || passwordSignIn.Session == nil || passwordSignIn.Session.Account.GooglePasswordRequired {
		t.Fatalf("password sign-in after setup failed: %v", err)
	}
}
