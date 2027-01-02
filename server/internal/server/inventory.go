package server

import (
	"context"
	"crypto/sha256"
	"errors"
	"time"

	"github.com/gorilla/websocket"
	"patronus/server/internal/protocol"
)

// Only the holder of this connection's authenticated identity can answer,
// and only for the snapshot sent on this connection. An interrupted or
// malformed exchange must not invalidate any keys.
func missingPrekeys(ids [][]byte, reply []byte) ([][]byte, error) {
	if len(reply) != 1+len(ids) || reply[0] != byte(protocol.RequestPrekeyInventory) {
		return nil, errors.New("bad prekey inventory reply")
	}
	var missing [][]byte
	for i, flag := range reply[1:] {
		switch flag {
		case 0:
			missing = append(missing, ids[i])
		case 1:
		default:
			return nil, errors.New("bad prekey inventory flag")
		}
	}
	return missing, nil
}

func (s *Session) reconcilePrekeys(ctx context.Context) error {
	ids, err := s.server.repo.PrekeyIDs(ctx, s.identity)
	if err != nil || len(ids) == 0 {
		return err
	}
	if len(ids) > protocol.MaxPrekeysPerID {
		return errors.New("oversize prekey inventory")
	}
	frame := []byte{byte(protocol.ResponsePrekeyInventory)}
	for _, id := range ids {
		if len(id) != sha256.Size {
			return errors.New("invalid stored prekey ID")
		}
		frame = append(frame, id...)
	}
	if err := s.send(frame, true); err != nil {
		return err
	}
	if err := s.conn.SetReadDeadline(time.Now().Add(20 * time.Second)); err != nil {
		return err
	}
	kind, reply, err := s.conn.ReadMessage()
	if err != nil {
		return err
	}
	if kind != websocket.BinaryMessage {
		return errors.New("expected binary inventory")
	}
	missing, err := missingPrekeys(ids, reply)
	if err != nil {
		return err
	}
	return s.server.repo.RemoveMissingPrekeys(ctx, s.identity, missing)
}
