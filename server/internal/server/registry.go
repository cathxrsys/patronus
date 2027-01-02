package server

import (
	"sync"
	"time"
)

// Claim an identity before reading the mailbox or touching its prekeys. Only
// publish the connection for live delivery and bearer tokens after sync.
type Registry struct {
	mu       sync.RWMutex
	owners   map[string]*Session
	sessions map[string]*Session
	tokens   map[string]*Session
}

func NewRegistry() *Registry {
	return &Registry{
		owners:   make(map[string]*Session),
		sessions: make(map[string]*Session),
		tokens:   make(map[string]*Session),
	}
}

func (r *Registry) Claim(identity string, session *Session) bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.owners[identity] != nil {
		return false
	}
	r.owners[identity] = session
	return true
}

func (r *Registry) Syncing(identity string) bool {
	r.mu.RLock()
	defer r.mu.RUnlock()
	return r.owners[identity] != nil && r.sessions[identity] == nil
}

func (r *Registry) Add(identity string, session *Session) bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.owners[identity] != session {
		return false
	}
	r.sessions[identity] = session
	if session.accessToken != "" {
		r.tokens[session.accessToken] = session
	}
	return true
}

func (r *Registry) Remove(identity string, session *Session) time.Time {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.owners[identity] != session {
		return time.Time{}
	}
	delete(r.owners, identity)
	if r.sessions[identity] != session {
		return time.Time{}
	}
	delete(r.sessions, identity)
	if current := r.tokens[session.accessToken]; current == session {
		delete(r.tokens, session.accessToken)
	}
	return time.Now()
}

func (r *Registry) Find(identity string) *Session {
	r.mu.RLock()
	defer r.mu.RUnlock()
	return r.sessions[identity]
}

func (r *Registry) FindByToken(token string) *Session {
	r.mu.RLock()
	defer r.mu.RUnlock()
	return r.tokens[token]
}
