package server

import (
	"slices"
	"sync"
	"time"
)

type Registry struct {
	mu       sync.RWMutex
	sessions map[string][]*Session
	tokens   map[string]*Session
}

func NewRegistry() *Registry {
	return &Registry{
		sessions: make(map[string][]*Session),
		tokens:   make(map[string]*Session),
	}
}

func (r *Registry) Add(identity string, session *Session) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.sessions[identity] = append(r.sessions[identity], session)
	if session.accessToken != "" {
		r.tokens[session.accessToken] = session
	}
}

func (r *Registry) Remove(identity string, session *Session) time.Time {
	r.mu.Lock()
	defer r.mu.Unlock()
	var disconnected time.Time
	active := r.sessions[identity]
	if i := slices.Index(active, session); i >= 0 {
		active = slices.Delete(active, i, i+1)
		if len(active) == 0 {
			delete(r.sessions, identity)
			disconnected = time.Now()
		} else {
			r.sessions[identity] = active
		}
	}
	if session.accessToken != "" {
		if current, ok := r.tokens[session.accessToken]; ok && current == session {
			delete(r.tokens, session.accessToken)
		}
	}
	return disconnected
}

func (r *Registry) Find(identity string) *Session {
	r.mu.RLock()
	defer r.mu.RUnlock()
	active := r.sessions[identity]
	if len(active) == 0 {
		return nil
	}
	return active[len(active)-1]
}

func (r *Registry) FindByToken(token string) *Session {
	r.mu.RLock()
	defer r.mu.RUnlock()
	return r.tokens[token]
}
