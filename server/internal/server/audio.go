package server

import (
	"context"
	"crypto/rand"
	"encoding/binary"
	"encoding/hex"
	"net/http"
	"sync"
	"time"

	"github.com/gorilla/websocket"
	"patronus/server/internal/protocol"
)

const (
	audioTicketSize = 32
	audioTicketTTL  = 10 * time.Second
	audioQueueSize  = 6 // 120 ms of 20 ms Opus frames
	audioMaxAge     = 120 * time.Millisecond
	audioMinSize    = 8 + 16 + 1 // counter, AEAD tag, at least one Opus byte
	audioMaxSize    = 8 + 16 + 4000
)

type audioBinding struct {
	owner, peer string
	callID      uint64
}

type audioGrant struct {
	audioBinding
	expires time.Time
}

// Chat presence, offline sync and push routing never see these connections.
type audioRegistry struct {
	mu      sync.Mutex
	tickets map[string]audioGrant
	active  map[string]*audioSession
}

func (r *audioRegistry) removeTicket(token string) {
	if token == "" {
		return
	}
	r.mu.Lock()
	delete(r.tickets, token)
	r.mu.Unlock()
}

func (s *Session) handleAudioTicket(ctx context.Context, requestID uint32, body []byte) {
	if len(body) != protocol.PubKeySize+8 {
		return
	}
	peer := protocol.HexIdentity(body[:protocol.PubKeySize])
	id := binary.BigEndian.Uint64(body[protocol.PubKeySize:])
	if id == 0 || peer == s.identityHex || !s.allowProvisionalStream(ctx, peer) {
		return
	}

	response := make([]byte, 1+protocol.RequestIDSize+audioTicketSize)
	response[0] = byte(protocol.ResponseAudioTicket)
	protocol.PutUint32(response[1:], requestID)
	token := response[1+protocol.RequestIDSize:]
	if _, err := rand.Read(token); err != nil {
		return
	}

	// At most one outstanding grant per chat session. shutdown revokes it,
	// but never tears down an already established media connection.
	s.mu.Lock()
	if s.closed {
		s.mu.Unlock()
		return
	}
	r := &s.server.audio
	r.mu.Lock()
	if r.tickets == nil {
		r.tickets = make(map[string]audioGrant)
	}
	delete(r.tickets, s.audioTicket)
	s.audioTicket = hex.EncodeToString(token)
	r.tickets[s.audioTicket] = audioGrant{audioBinding{s.identityHex, peer, id}, time.Now().Add(audioTicketTTL)}
	r.mu.Unlock()
	s.mu.Unlock()
	_ = s.send(response, true)
}

func (r *audioRegistry) consume(token string) (audioBinding, bool) {
	r.mu.Lock()
	defer r.mu.Unlock()
	grant, ok := r.tickets[token]
	delete(r.tickets, token)
	return grant.audioBinding, ok && time.Now().Before(grant.expires)
}

type audioFrame struct {
	data   []byte
	queued time.Time
}

type audioSession struct {
	audioBinding
	conn  *websocket.Conn
	queue chan audioFrame
}

func (r *audioRegistry) add(a *audioSession) {
	r.mu.Lock()
	if r.active == nil {
		r.active = make(map[string]*audioSession)
	}
	old := r.active[a.owner]
	r.active[a.owner] = a
	r.mu.Unlock()
	if old != nil {
		_ = old.conn.Close()
	}
}

func (r *audioRegistry) remove(a *audioSession) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.active[a.owner] == a {
		delete(r.active, a.owner)
	}
}

// Both participants must independently name one another and the same call.
// An old reader must not relay after a reconnect supersedes its socket.
func (r *audioRegistry) peer(a *audioSession) *audioSession {
	r.mu.Lock()
	defer r.mu.Unlock()
	b := r.active[a.peer]
	if r.active[a.owner] != a || b == nil || b.peer != a.owner || b.callID != a.callID {
		return nil
	}
	return b
}

// Never block the sender on a slow receiver. The channel is not closed on
// disconnect: a reader may still hold a reference to a replaced peer.
func (a *audioSession) enqueue(data []byte) {
	frame := audioFrame{data, time.Now()}
	select {
	case a.queue <- frame:
		return
	default:
	}
	select {
	case <-a.queue:
	default:
	}
	select {
	case a.queue <- frame:
	default:
	}
}

func (s *Server) handleAudio(w http.ResponseWriter, req *http.Request) {
	if !websocket.IsWebSocketUpgrade(req) || req.Header.Get("X-Protocol-Version") != protocol.ProtocolVersion {
		http.NotFound(w, req)
		return
	}
	binding, ok := s.audio.consume(extractBearerToken(req.Header.Get("Authorization")))
	if !ok {
		http.NotFound(w, req)
		return
	}
	s.sessionLifetimes.RLock()
	defer s.sessionLifetimes.RUnlock()
	if s.baseCtx.Err() != nil {
		return
	}
	conn, err := s.upgrader.Upgrade(w, req, nil)
	if err != nil {
		return
	}
	stop := context.AfterFunc(s.baseCtx, func() { _ = conn.Close() })
	defer stop()

	a := &audioSession{binding, conn, make(chan audioFrame, audioQueueSize)}
	s.audio.add(a)
	defer s.audio.remove(a)
	conn.SetReadLimit(audioMaxSize)
	refresh := func(string) error { return conn.SetReadDeadline(time.Now().Add(7 * time.Second)) }
	conn.SetPongHandler(refresh)
	_ = refresh("")

	ctx, cancel := context.WithCancel(s.baseCtx)
	done := make(chan struct{})
	go func() {
		defer close(done)
		defer conn.Close()
		a.writeLoop(ctx, &s.audio)
	}()
	defer func() {
		cancel()
		_ = conn.Close()
		<-done
	}()

	// Normal traffic is 50 frames/s. Allow short TCP bursts.
	limit := &rateLimiter{tokens: 100, maxTokens: 100, refillPerSec: 75, last: time.Now()}
	for {
		kind, data, err := conn.ReadMessage()
		if err != nil || kind != websocket.BinaryMessage || len(data) < audioMinSize {
			return
		}
		if limit.allow() {
			if peer := s.audio.peer(a); peer != nil {
				peer.enqueue(data)
			}
		}
	}
}

func (a *audioSession) writeLoop(ctx context.Context, registry *audioRegistry) {
	tick := time.NewTicker(time.Second)
	defer tick.Stop()
	for {
		var data []byte
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
			// One-byte status, distinct from all encrypted frames. Detect
			// a vanished peer even during silence or chat reconnect.
			data = []byte{0}
			if registry.peer(a) != nil {
				data[0] = 1
			}
			if err := a.conn.WriteControl(websocket.PingMessage, nil, time.Now().Add(time.Second)); err != nil {
				return
			}
		case frame := <-a.queue:
			if time.Since(frame.queued) > audioMaxAge {
				continue
			}
			data = frame.data
		}
		_ = a.conn.SetWriteDeadline(time.Now().Add(time.Second))
		if err := a.conn.WriteMessage(websocket.BinaryMessage, data); err != nil {
			return
		}
	}
}
