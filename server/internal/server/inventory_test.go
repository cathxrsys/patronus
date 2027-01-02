package server

import (
	"bytes"
	"sync"
	"testing"

	"patronus/server/internal/protocol"
)

func TestPrekeyInventory(t *testing.T) {
	ids := [][]byte{{1}, {2}, {3}}
	op := byte(protocol.RequestPrekeyInventory)
	for _, test := range []struct {
		flags []byte
		want  [][]byte
	}{
		{[]byte{1, 1, 1}, nil}, // normal reconnect
		{[]byte{0, 0, 0}, ids}, // mnemonic restore
		{[]byte{0, 1, 0}, [][]byte{ids[0], ids[2]}},
	} {
		got, err := missingPrekeys(ids, append([]byte{op}, test.flags...))
		if err != nil || len(got) != len(test.want) {
			t.Fatalf("inventory %v returned %v, %v", test.flags, got, err)
		}
		for i, id := range test.want {
			if !bytes.Equal(got[i], id) {
				t.Fatalf("wrong key removed: %v", got)
			}
		}
	}
	for _, frame := range [][]byte{nil, {op}, {op, 0, 1}, {op, 0, 0, 2}, {op, 1, 1, 1, 0}, {op + 1, 0, 0, 0}} {
		if got, err := missingPrekeys(ids, frame); got != nil || err == nil {
			t.Fatalf("malformed inventory %v returned %v, %v", frame, got, err)
		}
	}
}

func TestExclusiveMailbox(t *testing.T) {
	r := NewRegistry()
	first := &Session{accessToken: "first"}
	second := &Session{accessToken: "second"}
	if !r.Claim("user", first) || !r.Syncing("user") || r.Find("user") != nil || r.FindByToken("first") != nil {
		t.Fatal("identity should be reserved but not online during sync")
	}
	if r.Claim("user", second) || r.Add("user", second) {
		t.Fatal("second connection acquired a syncing mailbox")
	}
	if !r.Add("user", first) || r.Syncing("user") || r.Claim("user", second) {
		t.Fatal("failed to protect active session")
	}
	if !r.Remove("user", second).IsZero() || r.Find("user") != first ||
		r.FindByToken("first") != first || r.FindByToken("second") != nil {
		t.Fatal("rejected session interfered with active session")
	}
	if r.Remove("user", first).IsZero() || r.FindByToken("first") != nil || !r.Claim("user", second) {
		t.Fatal("disconnect did not release identity")
	}
	if !r.Remove("user", second).IsZero() || !r.Claim("user", first) {
		t.Fatal("interrupted sync should release identity without changing last seen")
	}
}

func TestConcurrentClaims(t *testing.T) {
	r := NewRegistry()
	var group sync.WaitGroup
	winners := make(chan *Session, 16)
	for i := 0; i < cap(winners); i++ {
		group.Add(1)
		go func() {
			defer group.Done()
			s := &Session{}
			if r.Claim("same-account", s) {
				winners <- s
			}
		}()
	}
	group.Wait()
	if len(winners) != 1 || !r.Add("same-account", <-winners) {
		t.Fatal("exactly one connection must be able to finish sync")
	}
}
