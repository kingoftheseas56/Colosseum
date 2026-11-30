package httpserver

import (
	"encoding/json"
	"strings"
	"testing"

	"github.com/kingoftheseas56/Colosseum-Account-Service/internal/account"
)

func TestAccountResponseDoesNotPublishReservedUsername(t *testing.T) {
	const privateUsername = "user_private_reservation"
	value := account.Account{ID: "account-1", CanonicalUsername: privateUsername, GooglePasswordRequired: true}
	for name, response := range map[string]any{
		"session": encodeSession(account.IssuedSession{Account: value}),
		"profile": encodeProfile(account.Profile{Account: value}),
	} {
		t.Run(name, func(t *testing.T) {
			payload, err := json.Marshal(response)
			if err != nil || strings.Contains(string(payload), privateUsername) ||
				!strings.Contains(string(payload), `"username":""`) ||
				!strings.Contains(string(payload), `"username_unselected":true`) {
				t.Fatalf("invalid public account identity: %s (%v)", payload, err)
			}
		})
	}
	value.DisplayUsername = "user_abcdefghijklmnopqrs"
	named := encodeAccount(value)
	if named.Username != value.DisplayUsername || named.UsernameUnselected {
		t.Fatalf("user-chosen username was misclassified: %#v", named)
	}
}

func TestAccountResponseUsesCanonicalBuiltinAvatarID(t *testing.T) {
	profile := account.Profile{Account: account.Account{
		ID:              "account-1",
		DisplayUsername: "AvatarOwner",
		BuiltinAvatarID: "laurel",
	}}

	payload, err := json.Marshal(encodeProfile(profile))
	if err != nil {
		t.Fatal(err)
	}

	var got map[string]any
	if err := json.Unmarshal(payload, &got); err != nil {
		t.Fatal(err)
	}
	if got["builtin_avatar_id"] != "laurel" {
		t.Fatalf("builtin_avatar_id = %#v", got["builtin_avatar_id"])
	}
	if _, exists := got["avatar_id"]; exists {
		t.Fatal("stale avatar_id alias leaked into production API")
	}
}
