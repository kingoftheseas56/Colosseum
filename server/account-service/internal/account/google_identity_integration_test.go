package account

import (
	"context"
	"errors"
	"testing"
)

func TestGoogleEnrollmentSignsInAndRecoversSameAccount(t *testing.T) {
	fixture := newServiceFixture(t)
	ctx := context.Background()
	const subject = "google-fixture-subject-1"
	const otherSubject = "google-fixture-subject-2"
	const username = "google_fixture"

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
	const purpose = "signup"

	challenge, err := fixture.service.StartGoogleChallenge(ctx, deviceAInstall, purpose, "android", "192.0.2.8")
	if err != nil || len(challenge) != 43 {
		t.Fatalf("start Google proof challenge: %v", err)
	}
	for _, wrong := range [][3]string{
		{deviceBInstall, purpose, "android"},
		{deviceAInstall, "signin", "android"},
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
