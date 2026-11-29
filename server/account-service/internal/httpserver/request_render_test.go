package httpserver

import (
	"net/http/httptest"
	"testing"
)

func TestClientNetworkKeyRenderPublicIngress(t *testing.T) {
	t.Setenv("FLY_APP_NAME", "")
	t.Setenv("RENDER", "true")
	t.Setenv("RENDER_SERVICE_TYPE", "web")
	t.Setenv("TRUST_RENDER_PUBLIC_INGRESS", "true")

	tests := []struct {
		name      string
		addresses []string
		want      string
	}{
		{"IPv4 visitor", []string{"198.51.100.42"}, "198.51.100.42"},
		{"IPv6 visitor", []string{"2001:db8:1234:5678::123"}, "2001:db8:1234:5678::/64"},
		{"missing address", nil, "203.0.113.9"},
		{"malformed address", []string{"invalid"}, "203.0.113.9"},
		{"multiple addresses", []string{"198.51.100.42", "198.51.100.43"}, "203.0.113.9"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			r := httptest.NewRequest("POST", "/v1/accounts", nil)
			r.RemoteAddr = "203.0.113.9:4321"
			for _, address := range tt.addresses {
				r.Header.Add("CF-Connecting-IP", address)
			}

			if got := clientNetworkKey(r); got != tt.want {
				t.Fatalf("clientNetworkKey = %q, want %q", got, tt.want)
			}
		})
	}
}

func TestClientNetworkKeyRequiresRenderPublicIngressOptIn(t *testing.T) {
	t.Setenv("FLY_APP_NAME", "")
	tests := []struct {
		name, render, serviceType, trust string
	}{
		{"non-Render deployment", "", "", "true"},
		{"Render service without opt-in", "true", "web", ""},
		{"Render private service", "true", "pserv", "true"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Setenv("RENDER", tt.render)
			t.Setenv("RENDER_SERVICE_TYPE", tt.serviceType)
			t.Setenv("TRUST_RENDER_PUBLIC_INGRESS", tt.trust)
			r := httptest.NewRequest("POST", "/v1/accounts", nil)
			r.RemoteAddr = "203.0.113.9:4321"
			r.Header.Set("CF-Connecting-IP", "198.51.100.42")

			if got := clientNetworkKey(r); got != "203.0.113.9" {
				t.Fatalf("clientNetworkKey = %q, want socket peer", got)
			}
		})
	}
}
