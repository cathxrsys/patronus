package server

import (
	"context"
	"net/http"
	"strings"
)

type sessionPrincipal struct {
	IdentityHex string
}

type sessionPrincipalContextKey struct{}

func (s *Server) requireSessionToken(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		token := extractBearerToken(r.Header.Get("Authorization"))
		session := s.sessions.FindByToken(token)
		if token == "" || session == nil || session.identityHex == "" {
			if s.proxy != nil {
				s.proxy.ServeHTTP(w, r)
			} else {
				http.NotFound(w, r)
			}
			return
		}

		// File and FCM-config endpoints are member-only.
		if session.provisional.Load() {
			w.WriteHeader(http.StatusForbidden)
			return
		}

		principal := sessionPrincipal{IdentityHex: session.identityHex}
		ctx := context.WithValue(r.Context(), sessionPrincipalContextKey{}, principal)
		next.ServeHTTP(w, r.WithContext(ctx))
	})
}

func principalFromContext(ctx context.Context) (sessionPrincipal, bool) {
	principal, ok := ctx.Value(sessionPrincipalContextKey{}).(sessionPrincipal)
	return principal, ok
}

func extractBearerToken(value string) string {
	scheme, token, ok := strings.Cut(strings.TrimSpace(value), " ")
	if !ok || !strings.EqualFold(scheme, "Bearer") {
		return ""
	}
	return strings.TrimSpace(token)
}
