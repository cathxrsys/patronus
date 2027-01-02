package server

import (
	"context"
	"log/slog"
	"net/http"
	"strings"

	"github.com/gorilla/websocket"

	"patronus/server/internal/protocol"
)

func (s *Server) handleRoot(w http.ResponseWriter, r *http.Request) {
	if websocket.IsWebSocketUpgrade(r) {
		s.handleWebSocket(w, r)
		return
	}

	if r.URL.EscapedPath() == "/" && s.cfg.RedirectTarget != "" {
		w.Header().Set("Location", s.cfg.RedirectTarget)
		w.WriteHeader(http.StatusFound)
		return
	}
	if s.proxy != nil {
		s.proxy.ServeHTTP(w, r)
		return
	}
	w.WriteHeader(http.StatusForbidden)
}

func (s *Server) handleWebSocket(w http.ResponseWriter, r *http.Request) {
	s.sessionLifetimes.RLock()
	defer s.sessionLifetimes.RUnlock()
	if s.baseCtx.Err() != nil {
		return
	}
	conn, err := s.upgrader.Upgrade(w, r, nil)
	if err != nil {
		s.logger.Warn("websocket upgrade failed", slog.Any("error", err))
		return
	}

	conn.SetReadLimit(protocol.MaxWSMessageSize)

	clientProtocolVersion := strings.TrimSpace(r.Header.Get("X-Protocol-Version"))
	session := NewSession(s, conn, r.RemoteAddr, clientProtocolVersion)
	session.inventory = r.Header.Get("X-Prekey-Inventory") == "1"
	stop := context.AfterFunc(s.baseCtx, func() { _ = conn.Close() })
	defer stop()
	session.Run(s.baseCtx)
}
