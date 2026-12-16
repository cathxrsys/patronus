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
	mediaTicketSize = 32
	mediaTicketTTL  = 10 * time.Second
	audioQueueSize  = 6 // 120 ms of 20 ms Opus frames
	audioMaxAge     = 120 * time.Millisecond
	mediaMinSize    = 8 + 16 + 1 // counter, AEAD tag, at least one Opus byte
	audioMaxSize    = 8 + 16 + 4000
	videoMaxSize    = 256 * 1024
)

type mediaBinding struct {
	owner, peer string
	callID      uint64
}

type mediaGrant struct {
	mediaBinding
	expires time.Time
}

// Chat presence, offline sync and push routing never see these connections.
type mediaRegistry struct {
	mu      sync.Mutex
	tickets map[string]mediaGrant
	active  map[string]*mediaSession
}

func (r *mediaRegistry) removeTicket(token string) {
	if token == "" {
		return
	}
	r.mu.Lock()
	delete(r.tickets, token)
	r.mu.Unlock()
}

func (s *Session) handleMediaTicket(ctx context.Context, requestID uint32, body []byte, video bool) {
	if len(body) != protocol.PubKeySize+8 {
		return
	}
	peer := protocol.HexIdentity(body[:protocol.PubKeySize])
	id := binary.BigEndian.Uint64(body[protocol.PubKeySize:])
	if id == 0 || peer == s.identityHex || !s.allowProvisionalStream(ctx, peer) {
		return
	}

	response := make([]byte, 1+protocol.RequestIDSize+mediaTicketSize)
	r, pending := &s.server.audio, &s.audioTicket
	response[0] = byte(protocol.ResponseAudioTicket)
	if video {
		r, pending = &s.server.video, &s.videoTicket
		response[0] = byte(protocol.ResponseVideoTicket)
	}
	protocol.PutUint32(response[1:], requestID)
	token := response[1+protocol.RequestIDSize:]
	if _, err := rand.Read(token); err != nil {
		return
	}

	// At most one outstanding grant per medium per chat session. shutdown revokes it,
	// but never tears down an already established media connection.
	s.mu.Lock()
	if s.closed {
		s.mu.Unlock()
		return
	}

	r.mu.Lock()
	if r.tickets == nil {
		r.tickets = make(map[string]mediaGrant)
	}
	delete(r.tickets, *pending)
	*pending = hex.EncodeToString(token)
	r.tickets[*pending] = mediaGrant{mediaBinding{s.identityHex, peer, id}, time.Now().Add(mediaTicketTTL)}
	r.mu.Unlock()
	s.mu.Unlock()
	_ = s.send(response, true)
}

func (r *mediaRegistry) consume(token string) (mediaBinding, bool) {
	r.mu.Lock()
	defer r.mu.Unlock()
	grant, ok := r.tickets[token]
	delete(r.tickets, token)
	return grant.mediaBinding, ok && time.Now().Before(grant.expires)
}

type mediaFrame struct {
	data   []byte
	queued time.Time
}

type mediaSession struct {
	mediaBinding
	conn         *websocket.Conn
	queue        chan mediaFrame
	videoCapable bool
}

func (r *mediaRegistry) add(a *mediaSession) {
	r.mu.Lock()
	if r.active == nil {
		r.active = make(map[string]*mediaSession)
	}
	old := r.active[a.owner]
	r.active[a.owner] = a
	r.mu.Unlock()
	if old != nil {
		_ = old.conn.Close()
	}
}

func (r *mediaRegistry) remove(a *mediaSession) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.active[a.owner] == a {
		delete(r.active, a.owner)
	}
}

// Both participants must independently name one another and the same call.
// An old reader must not relay after a reconnect supersedes its socket.
func (r *mediaRegistry) peer(a *mediaSession) *mediaSession {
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
func (a *mediaSession) enqueue(data []byte) {
	frame := mediaFrame{data, time.Now()}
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

func (s *Server) mediaHandler(registry *mediaRegistry) http.HandlerFunc {
	return func(w http.ResponseWriter, req *http.Request) {
		if !websocket.IsWebSocketUpgrade(req) || req.Header.Get("X-Protocol-Version") != protocol.ProtocolVersion {
			http.NotFound(w, req)
			return
		}
		binding, ok := registry.consume(extractBearerToken(req.Header.Get("Authorization")))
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

		queueSize, maxSize, maxAge := audioQueueSize, audioMaxSize, audioMaxAge
		var bandwidth *rateLimiter
		if registry == &s.video {
			queueSize, maxSize, maxAge = 3, videoMaxSize, 200*time.Millisecond
			// Limit sustained bandwidth to 4 Mbit/s, allowing bursts for IDR frames.
			bandwidth = &rateLimiter{tokens: 512000, maxTokens: 512000, refillPerSec: 500000, last: time.Now()}
		}
		a := &mediaSession{mediaBinding: binding, conn: conn, queue: make(chan mediaFrame, queueSize),
			videoCapable: registry == &s.audio && req.Header.Get("X-Call-Video") == "h264-v1"}
		registry.add(a)
		defer registry.remove(a)
		conn.SetReadLimit(int64(maxSize))
		refresh := func(string) error { return conn.SetReadDeadline(time.Now().Add(7 * time.Second)) }
		conn.SetPongHandler(refresh)
		_ = refresh("")

		ctx, cancel := context.WithCancel(s.baseCtx)
		done := make(chan struct{})
		go func() {
			defer close(done)
			defer conn.Close()
			a.writeLoop(ctx, registry, maxAge)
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
			if err != nil || kind != websocket.BinaryMessage || len(data) < mediaMinSize {
				return
			}
			if bandwidth != nil && !bandwidth.consume(float64(len(data))) {
				return
			}
			if limit.allow() {
				if peer := registry.peer(a); peer != nil {
					peer.enqueue(data)
				}
			}
		}
	}
}

func (a *mediaSession) writeLoop(ctx context.Context, registry *mediaRegistry, maxAge time.Duration) {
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
			if peer := registry.peer(a); peer != nil {
				data[0] = 1
				// Legacy clients only understand 0/1. Advertise H.264 only on
				// negotiated audio connections, without changing protocol v5.
				if a.videoCapable && peer.videoCapable {
					data[0] = 2
				}
			}
			if err := a.conn.WriteControl(websocket.PingMessage, nil, time.Now().Add(time.Second)); err != nil {
				return
			}
		case frame := <-a.queue:
			if time.Since(frame.queued) > maxAge {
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
