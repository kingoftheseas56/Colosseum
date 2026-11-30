package account

import (
	"context"
	"errors"
	"testing"
	"time"
)

func TestMicrosoftBrowserAttemptCreatesAccountOnceAndBindsDevice(t *testing.T) {
	fixture := newServiceFixture(t)
	ctx := context.Background()
	service := fixture.service
	input := SignInInput{DeviceInstallID: deviceAInstall, DeviceLabel: "Windows", Platform: "windows", SourceKey: "192.0.2.15"}
	const subject = "shared-provider-fixture"
	google, err := service.CreateGoogleAccount(ctx, subject, CreateAccountInput{
		Username: "fixture_google", DeviceInstallID: input.DeviceInstallID,
		DeviceLabel: input.DeviceLabel, Platform: input.Platform, SourceKey: input.SourceKey,
	})
	if err != nil {
		t.Fatal(err)
	}

	attempt, err := service.StartMicrosoftAttempt(ctx, input, "fixture-pkce", "")
	if err != nil {
		t.Fatal(err)
	}
	if _, _, pending, err := service.ContinueMicrosoft(ctx, attempt.PollToken, input.DeviceInstallID, input.SourceKey); !pending || err != nil {
		t.Fatalf("expected pending app flow, got %v %v", pending, err)
	}
	if _, _, _, err := service.ContinueMicrosoft(ctx, attempt.State, input.DeviceInstallID, input.SourceKey); !errors.Is(err, ErrInvalidCredentials) {
		t.Fatalf("browser state released app result: %v", err)
	}
	if _, _, _, err := service.ContinueMicrosoft(ctx, attempt.PollToken, deviceBInstall, input.SourceKey); !errors.Is(err, ErrInvalidCredentials) {
		t.Fatalf("wrong device reached the pending flow: %v", err)
	}
	nonce, verifier, err := service.ClaimMicrosoftCallback(ctx, attempt.State)
	if err != nil || nonce != attempt.Nonce || verifier != attempt.CodeVerifier {
		t.Fatalf("claim callback: %v", err)
	}
	if _, _, err := service.ClaimMicrosoftCallback(ctx, attempt.State); !errors.Is(err, ErrInvalidCredentials) {
		t.Fatalf("browser state reused: %v", err)
	}
	if err := service.FinishMicrosoftCallback(ctx, attempt.State, subject); err != nil {
		t.Fatal(err)
	}
	result, created, pending, err := service.ContinueMicrosoft(ctx, attempt.PollToken, input.DeviceInstallID, input.SourceKey)
	if err != nil || !created || pending || result.Session == nil {
		t.Fatalf("create Microsoft account: created=%v pending=%v err=%v", created, pending, err)
	}
	session := result.Session
	if session.Account.ID == google.Session.Account.ID || session.Account.DisplayUsername != "" ||
		session.Account.GooglePasswordRequired || !session.Account.MicrosoftPasswordRequired {
		t.Fatal("Microsoft account shared another provider identity or exposes a generated name")
	}
	if _, _, _, err := service.ContinueMicrosoft(ctx, attempt.PollToken, input.DeviceInstallID, input.SourceKey); !errors.Is(err, ErrInvalidCredentials) {
		t.Fatalf("app poll token reused: %v", err)
	}

	returning, err := service.StartMicrosoftAttempt(ctx, input, "fixture-pkce", "")
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err := service.ClaimMicrosoftCallback(ctx, returning.State); err != nil {
		t.Fatal(err)
	}
	if err := service.FinishMicrosoftCallback(ctx, returning.State, subject); err != nil {
		t.Fatal(err)
	}
	result, created, pending, err = service.ContinueMicrosoft(ctx, returning.PollToken, input.DeviceInstallID, input.SourceKey)
	if err != nil || created || pending || result.Session == nil || result.Session.Account.ID != session.Account.ID {
		t.Fatalf("returning Microsoft user did not recover stable identity: %v", err)
	}
	auth, err := service.AuthenticateAccessToken(ctx, result.Session.AccessToken)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := service.RenameUsername(ctx, auth, RenameUsernameInput{NewUsername: "microsoft_fixture"}); err != nil {
		t.Fatal(err)
	}
	auth, err = service.AuthenticateAccessToken(ctx, result.Session.AccessToken)
	if err != nil {
		t.Fatal(err)
	}
	recheck, err := service.StartMicrosoftAttempt(ctx, input, "fixture-pkce", auth.SessionID)
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err := service.ClaimMicrosoftCallback(ctx, recheck.State); err != nil {
		t.Fatal(err)
	}
	if err := service.FinishMicrosoftCallback(ctx, recheck.State, subject); err != nil {
		t.Fatal(err)
	}
	if _, _, _, err := service.ContinueMicrosoft(ctx, recheck.PollToken, input.DeviceInstallID, input.SourceKey); !errors.Is(err, ErrInvalidCredentials) {
		t.Fatalf("password proof was accepted by the public sign-in flow: %v", err)
	}
	if ready, err := service.MicrosoftPasswordReady(ctx, auth, recheck.PollToken); !ready || err != nil {
		t.Fatalf("expected Microsoft password authorization: %v %v", ready, err)
	}
	if pending, err := service.FinishMicrosoftPassword(ctx, auth, recheck.PollToken, testPassword); pending || err != nil {
		t.Fatalf("add password: %v %v", pending, err)
	}
	input.Username = "microsoft_fixture"
	input.Password = testPassword
	result, err = service.SignIn(ctx, input)
	if err != nil || result.Session == nil || result.Session.Account.MicrosoftPasswordRequired ||
		result.Session.Account.ID != session.Account.ID {
		t.Fatalf("password did not restore the same Microsoft account: %v", err)
	}
}

func TestMicrosoftCallbackExpiry(t *testing.T) {
	fixture := newServiceFixture(t)
	ctx := context.Background()
	input := SignInInput{DeviceInstallID: deviceAInstall, DeviceLabel: "Windows", Platform: "windows", SourceKey: "192.0.2.16"}
	attempt, err := fixture.service.StartMicrosoftAttempt(ctx, input, "fixture-pkce", "")
	if err != nil {
		t.Fatal(err)
	}
	fixture.clock.Advance(6 * time.Minute)
	if _, _, err := fixture.service.ClaimMicrosoftCallback(ctx, attempt.State); !errors.Is(err, ErrInvalidCredentials) {
		t.Fatalf("expired browser state was accepted: %v", err)
	}
	if _, _, _, err := fixture.service.ContinueMicrosoft(ctx, attempt.PollToken, input.DeviceInstallID, input.SourceKey); !errors.Is(err, ErrInvalidCredentials) {
		t.Fatalf("expired app token was accepted: %v", err)
	}
}
