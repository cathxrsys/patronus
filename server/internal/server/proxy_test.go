package server

import (
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"patronus/server/internal/config"
)

func TestFallbackRouting(t *testing.T) {
	panel := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		data, err := io.ReadAll(r.Body)
		if err != nil {
			t.Error(err)
		}
		fmt.Fprintf(w, "%s %s [%s] %s", r.Method, r.URL.RequestURI(), r.Header.Get("Authorization"), data)
	}))
	defer panel.Close()

	cfg := config.Default()
	cfg.ProxyTarget = panel.URL
	s, err := New(cfg, nil, slog.Default())
	if err != nil {
		t.Fatal(err)
	}
	for _, token := range []string{"member", "provisional"} {
		session := &Session{accessToken: token, identityHex: token}
		session.provisional.Store(token == "provisional")
		s.sessions.Claim(token, session)
		s.sessions.Add(token, session)
	}
	handler := s.handler()
	for _, tc := range []struct {
		method, path, token, body string
		status                    int
		want                      string
	}{
		{"GET", "/assets/a%2Fb?q=one%20two", "", "", 200, "GET /assets/a%2Fb?q=one%20two [] "},
		{"GET", "/panel", "panel-token", "", 200, "GET /panel [Bearer panel-token] "},
		{"POST", "/files", "expired", "data", 200, "POST /files [Bearer expired] data"},
		{"GET", "/fcm/client-config", "", "", 200, "GET /fcm/client-config [] "},
		{"GET", "/fcm/client-config", "member", "", 204, ""},
		{"GET", "/fcm/client-config", "provisional", "", 403, ""},
		{"HEAD", "/files/invalid", "member", "", 404, ""},
	} {
		req := httptest.NewRequest(tc.method, tc.path, strings.NewReader(tc.body))
		if tc.token != "" {
			req.Header.Set("Authorization", "Bearer "+tc.token)
		}
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		if rec.Code != tc.status || (tc.want != "" && rec.Body.String() != tc.want) {
			t.Errorf("%s %s (%s): got %d %q", tc.method, tc.path, tc.token, rec.Code, rec.Body.String())
		}
	}
}

func TestRedirectHTTPS(t *testing.T) {
	for _, tc := range []struct {
		port       int
		host, want string
	}{
		{443, "panel.example:80", "panel.example"},
		{8443, "[::1]:8080", "[::1]:8443"},
		{443, "[::1]", "[::1]"},
	} {
		s := Server{cfg: config.Config{Port: tc.port}}
		req := httptest.NewRequest("POST", "/a%2Fb?x=1&x=2", nil)
		req.Host = tc.host
		rec := httptest.NewRecorder()
		s.redirectHTTPS(rec, req)
		if rec.Code != 308 || rec.Header().Get("Location") != "https://"+tc.want+"/a%2Fb?x=1&x=2" {
			t.Errorf("redirect for %s: %d %s", tc.host, rec.Code, rec.Header().Get("Location"))
		}
	}
}

func TestRootRouting(t *testing.T) {
	const target = "https://example.org/welcome?lang=ru"
	panel := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusNoContent)
	}))
	defer panel.Close()

	for _, tc := range []struct {
		proxy, redirect, path string
		want                  int
		location              string
	}{
		{"", "", "/", 403, ""},
		{"", target, "/?from=client", 302, target},
		{"", target, "/asset", 403, ""},
		{panel.URL, "", "/", 204, ""},
		{panel.URL, target, "/", 302, target},
		{panel.URL, target, "/asset", 204, ""},
	} {
		cfg := config.Default()
		cfg.ProxyTarget, cfg.RedirectTarget = tc.proxy, tc.redirect
		s, err := New(cfg, nil, slog.Default())
		if err != nil {
			t.Fatal(err)
		}
		rec := httptest.NewRecorder()
		s.handler().ServeHTTP(rec, httptest.NewRequest("GET", tc.path, nil))
		if rec.Code != tc.want || rec.Header().Get("Location") != tc.location || rec.Body.Len() != 0 {
			t.Errorf("%+v: got %d Location=%q body=%q", tc, rec.Code, rec.Header().Get("Location"), rec.Body.String())
		}
	}
}
