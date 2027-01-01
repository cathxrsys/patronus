package server

import (
	"bytes"
	"context"
	"encoding/hex"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"patronus/server/internal/config"
	"patronus/server/internal/protocol"
)

func TestAudioRouting(t *testing.T) {
	var r mediaRegistry
	a := &mediaSession{mediaBinding: mediaBinding{"alice", "bob", 12}}
	b := &mediaSession{mediaBinding: mediaBinding{"bob", "carol", 12}}
	r.add(a)
	r.add(b)
	if r.peer(a) != nil {
		t.Fatal("one-sided binding")
	}
	b.peer, b.callID = "alice", 13
	if r.peer(a) != nil {
		t.Fatal("cross-call relay")
	}
	b.callID = 12
	if r.peer(a) != b || r.peer(b) != a {
		t.Fatal("reciprocal binding failed")
	}
	r.remove(b)
	if r.peer(a) != nil || r.peer(b) != nil {
		t.Fatal("disconnected session still paired")
	}

	r.tickets = map[string]mediaGrant{"expired": {a.mediaBinding, time.Now().Add(-time.Second)}}
	if _, ok := r.consume("expired"); ok {
		t.Fatal("accepted expired ticket")
	}
}

func TestAudioQueueDropsOldest(t *testing.T) {
	a := &mediaSession{queue: make(chan mediaFrame, audioQueueSize)}
	for i := 0; i < 100; i++ {
		a.enqueue([]byte{byte(i)})
	}
	if len(a.queue) != audioQueueSize {
		t.Fatal("unbounded queue")
	}
	for i := 100 - audioQueueSize; i < 100; i++ {
		if got := (<-a.queue).data[0]; got != byte(i) {
			t.Fatalf("got %d, want %d", got, i)
		}
	}
}

// Exercise the real chat reader/writer after authentication, without a
// database, then the production TLS upgrade, relay and reconnect paths.
func newAudioTestServer(t *testing.T) (*Server, *httptest.Server) {
	s, err := New(config.Default(), nil, slog.Default())
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	s.baseCtx = ctx
	mux := http.NewServeMux()
	mux.Handle("/", s.handler())
	mux.HandleFunc("/test-chat/", func(w http.ResponseWriter, r *http.Request) {
		conn, err := s.upgrader.Upgrade(w, r, nil)
		if err != nil {
			t.Error(err)
			return
		}
		session := NewSession(s, conn, "", protocol.ProtocolVersion)
		session.identityHex = strings.TrimPrefix(r.URL.Path, "/test-chat/")
		go session.writeLoop()
		session.readLoop(ctx)
	})
	ts := httptest.NewTLSServer(mux)
	t.Cleanup(ts.Close)
	t.Cleanup(cancel)
	return s, ts
}

func TestAudioOverSeparateWebSockets(t *testing.T) {
	s, ts := newAudioTestServer(t)
	dialer := websocket.Dialer{TLSClientConfig: ts.Client().Transport.(*http.Transport).TLSClientConfig}
	base := "wss" + strings.TrimPrefix(ts.URL, "https")
	dial := func(path, token string, allowed bool) *websocket.Conn {
		t.Helper()
		h := http.Header{}
		h.Set("X-Protocol-Version", protocol.ProtocolVersion)
		h.Set("Authorization", "Bearer "+token)
		c, resp, err := dialer.Dial(base+path, h)
		if resp != nil {
			defer resp.Body.Close()
		}
		if !allowed {
			if err == nil || resp == nil || resp.StatusCode != http.StatusNotFound {
				t.Fatalf("expected rejection, got %v", err)
			}
			return nil
		}
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { c.Close() })
		return c
	}
	read := func(c *websocket.Conn) []byte {
		t.Helper()
		c.SetReadDeadline(time.Now().Add(3 * time.Second))
		kind, data, err := c.ReadMessage()
		if err != nil || kind != websocket.BinaryMessage {
			t.Fatalf("read: %v", err)
		}
		return data
	}
	grant := func(chat *websocket.Conn, peer []byte, video bool) string {
		t.Helper()
		req := []byte{byte(protocol.RequestAudioTicket), 0, 0, 0, 42}
		expected := byte(protocol.ResponseAudioTicket)
		if video {
			req[0] = byte(protocol.RequestVideoTicket)
			expected = byte(protocol.ResponseVideoTicket)
		}
		req = append(req, peer...)
		req = append(req, 0, 0, 0, 0, 0, 0, 0, 99)
		if err := chat.WriteMessage(websocket.BinaryMessage, req); err != nil {
			t.Fatal(err)
		}
		reply := read(chat)
		if len(reply) != 5+mediaTicketSize || reply[0] != expected || !bytes.Equal(reply[1:5], req[1:5]) {
			t.Fatal("malformed ticket response")
		}
		return hex.EncodeToString(reply[5:])
	}
	ticket := func(chat *websocket.Conn, peer []byte) string { return grant(chat, peer, false) }
	alice, bob := bytes.Repeat([]byte{1}, 32), bytes.Repeat([]byte{2}, 32)
	chatA := dial("/test-chat/"+hex.EncodeToString(alice), "", true)
	chatB := dial("/test-chat/"+hex.EncodeToString(bob), "", true)
	const path = "/media/audio"
	old := ticket(chatA, bob)
	token := ticket(chatA, bob)
	dial(path, old, false)
	videoToken := grant(chatA, bob, true)
	dial("/media/video", token, false)
	dial(path, videoToken, false)
	va := dial("/media/video", videoToken, true)
	dial("/media/video", videoToken, false)
	vb := dial("/media/video", grant(chatB, alice, true), true)
	a := dial(path, token, true)
	dial(path, token, false)
	b := dial(path, ticket(chatB, alice), true)
	if s.sessions.Find(hex.EncodeToString(alice)) != nil {
		t.Fatal("audio claimed chat presence")
	}
	checkPair := func(c *websocket.Conn) {
		t.Helper()
		if !bytes.Equal(read(c), []byte{1}) {
			t.Fatal("missing peer heartbeat")
		}
	}
	relay := func(from, to *websocket.Conn, value byte) {
		t.Helper()
		frame := bytes.Repeat([]byte{value}, 104)
		if err := from.WriteMessage(websocket.BinaryMessage, frame); err != nil {
			t.Fatal(err)
		}
		data := read(to)
		for i := 0; i < 3 && len(data) == 1; i++ {
			data = read(to)
		}
		if !bytes.Equal(data, frame) {
			t.Fatal("payload changed")
		}
	}
	checkPair(a)
	checkPair(va)
	relay(va, vb, 6)
	relay(vb, va, 7)
	if err := va.WriteMessage(websocket.BinaryMessage, make([]byte, videoMaxSize+1)); err != nil {
		t.Fatal(err)
	}
	va.SetReadDeadline(time.Now().Add(2 * time.Second))
	if _, _, err := va.ReadMessage(); err == nil {
		t.Fatal("accepted oversized video packet")
	}
	// The rejected video packet must leave both audio connections intact.
	// Keep the chat reader inside ReadMessage on an incomplete large message.
	// Neither audio direction should depend on completion of that read.
	partial, err := chatA.NextWriter(websocket.BinaryMessage)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := partial.Write(bytes.Repeat([]byte{0xff}, 256*1024)); err != nil {
		t.Fatal(err)
	}
	relay(a, b, 1)
	relay(b, a, 2)
	if err := partial.Close(); err != nil {
		t.Fatal(err)
	}
	chatA.Close()
	relay(a, b, 3)
	replacement := dial(path, ticket(chatB, alice), true)
	checkPair(replacement)
	relay(a, replacement, 4)
	relay(replacement, a, 5)
	if err := replacement.WriteMessage(websocket.BinaryMessage, []byte{1}); err != nil {
		t.Fatal(err)
	}
	replacement.SetReadDeadline(time.Now().Add(time.Second))
	if _, _, err := replacement.ReadMessage(); err == nil {
		t.Fatal("accepted forged status frame")
	}
}

// Optional cross-language smoke test. See docs/en/DEVELOPMENT.md for the Qt target.
func TestQtAudioTransport(t *testing.T) {
	client := os.Getenv("PATRONUS_MEDIA_TEST_CLIENT")
	if client == "" {
		t.Skip("Qt transport test client not configured")
	}
	s, ts := newAudioTestServer(t)
	ctx, cancel := context.WithTimeout(s.baseCtx, 30*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, client, ts.Listener.Addr().String())
	// Once the pair is connected, break just one audio TCP connection.
	go func() {
		tick := time.NewTicker(50 * time.Millisecond)
		defer tick.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-tick.C:
				s.audio.mu.Lock()
				a := s.audio.active[strings.Repeat("01", 32)]
				s.audio.mu.Unlock()
				if a != nil && s.audio.peer(a) != nil {
					time.Sleep(1500 * time.Millisecond)
					a.conn.Close()
					return
				}
			}
		}
	}()
	out, err := cmd.CombinedOutput()
	t.Logf("%s", out)
	if err != nil {
		t.Fatal(err)
	}
}

func TestQtCallVideo(t *testing.T) {
	client := os.Getenv("PATRONUS_VIDEO_TEST_CLIENT")
	if client == "" {
		t.Skip("Qt video test client not configured")
	}
	s, ts := newAudioTestServer(t)
	ctx, cancel := context.WithTimeout(s.baseCtx, 30*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, client, ts.Listener.Addr().String())
	cmd.Env = append(os.Environ(), "PATRONUS_TEST_CAMERA=1", "QT_QPA_PLATFORM=offscreen")
	go func() {
		tick := time.NewTicker(50 * time.Millisecond)
		defer tick.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-tick.C:
				s.video.mu.Lock()
				a := s.video.active[strings.Repeat("01", 32)]
				s.video.mu.Unlock()
				if a != nil && s.video.peer(a) != nil {
					time.Sleep(3 * time.Second)
					a.conn.Close()
					return
				}
			}
		}
	}()
	out, err := cmd.CombinedOutput()
	t.Logf("%s", out)
	if err != nil {
		t.Fatal(err)
	}
}
