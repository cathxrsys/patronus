package server

import (
	"fmt"
	"net"
	"net/http"
	"net/http/httputil"
	"net/url"
	"strconv"
	"strings"
)

func newFallbackProxy(raw string) (http.Handler, error) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return nil, nil
	}
	target, err := url.Parse(raw)
	if err != nil || (target.Scheme != "http" && target.Scheme != "https") || target.Hostname() == "" ||
		target.User != nil || (target.Path != "" && target.Path != "/") || target.RawQuery != "" || target.ForceQuery || target.Fragment != "" {
		return nil, fmt.Errorf("proxy_target must be an HTTP or HTTPS origin, optionally with a port")
	}
	if port := target.Port(); port != "" {
		n, err := strconv.ParseUint(port, 10, 16)
		if err != nil || n == 0 {
			return nil, fmt.Errorf("invalid proxy_target port")
		}
	}
	return &httputil.ReverseProxy{Rewrite: func(req *httputil.ProxyRequest) {
		req.SetURL(target)
		// The target is a fixed origin and routing does not inspect the query.
		req.Out.URL.RawQuery = req.In.URL.RawQuery
		req.SetXForwarded()
	}}, nil
}

func (s *Server) redirectHTTPS(w http.ResponseWriter, r *http.Request) {
	// Use the original hostname and the configured TLS port, including for IPv6.
	host := (&url.URL{Host: r.Host}).Hostname()
	if host == "" {
		http.Error(w, "missing hostname", http.StatusBadRequest)
		return
	}
	if s.cfg.Port != 443 {
		host = net.JoinHostPort(host, strconv.Itoa(s.cfg.Port))
	} else if strings.Contains(host, ":") {
		host = "[" + host + "]"
	}
	location := url.URL{Scheme: "https", Host: host, Path: r.URL.Path, RawPath: r.URL.RawPath,
		RawQuery: r.URL.RawQuery, ForceQuery: r.URL.ForceQuery}
	w.Header().Set("Location", location.String())
	w.WriteHeader(http.StatusPermanentRedirect)
}
