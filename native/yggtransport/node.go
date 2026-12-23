// Package yggtransport embeds upstream Yggdrasil/netstack. No TUN, subnet routes,
// public proxy, DNS resolver or generic command execution is provided.
package yggtransport

import (
	"bytes"
	"context"
	"crypto/sha256"
	"crypto/subtle"
	"crypto/tls"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/coder/websocket"
	"github.com/yggdrasil-network/yggdrasil-go/src/config"
	"github.com/yggdrasil-network/yggdrasil-go/src/core"
	"github.com/yggdrasil-network/yggstack/src/netstack"
)

const maxBody = 100 * 1024 * 1024

type Node struct {
	mu       sync.Mutex
	core     *core.Core
	stack    *netstack.YggdrasilNetstack
	listener net.Listener
	sessions map[*Session]bool
	closed   bool
}

// GenerateIdentity returns private state. The caller MUST use the OS secret
// store, exclude backups and never log this value or put it in a QR/catalog.
func GenerateIdentity() (string, error) {
	cfg := config.GenerateConfig()
	cfg.AdminListen = "none"
	cfg.Listen = nil
	cfg.MulticastInterfaces = nil
	cfg.NodeInfoPrivacy = true
	cfg.NodeInfo = nil
	b, err := json.Marshal(cfg)
	return string(b), err
}

func NewNode(identity, peersJSON string) (*Node, error) {
	// ReadFrom tolerates a missing private key by generating one. Explicitly reject
	// missing identity so a damaged installation never silently changes address.
	var stored map[string]json.RawMessage
	if json.Unmarshal([]byte(identity), &stored) != nil || len(stored["PrivateKey"]) < 100 {
		return nil, errors.New("invalid persisted identity")
	}
	cfg := config.GenerateConfig()
	if _, err := cfg.ReadFrom(strings.NewReader(identity)); err != nil {
		return nil, errors.New("invalid identity")
	}
	var peers []string
	if err := json.Unmarshal([]byte(peersJSON), &peers); err != nil || len(peers) > 8 {
		return nil, errors.New("invalid approved peer list")
	}
	options := []core.SetupOption{core.NodeInfoPrivacy(true)}
	for _, peer := range peers {
		u, err := url.Parse(peer)
		if err != nil || (u.Scheme != "tcp" && u.Scheme != "tls") || u.Hostname() == "" || u.Port() == "" || u.User != nil {
			return nil, errors.New("invalid approved peer")
		}
		options = append(options, core.Peer{URI: peer})
	}
	c, err := core.New(cfg.Certificate, nil, options...)
	if err != nil {
		return nil, err
	}
	stack, err := netstack.CreateYggdrasilNetstack(c)
	if err != nil {
		c.Stop()
		return nil, err
	}
	return &Node{core: c, stack: stack, sessions: make(map[*Session]bool)}, nil
}

func (n *Node) Address() string { return n.core.Address().String() }

func (n *Node) Stop() {
	n.mu.Lock()
	if n.closed {
		n.mu.Unlock()
		return
	}
	n.closed = true
	if n.listener != nil {
		n.listener.Close()
	}
	sessions := make([]*Session, 0, len(n.sessions))
	for s := range n.sessions {
		sessions = append(sessions, s)
	}
	n.mu.Unlock()
	for _, s := range sessions {
		s.Close()
	}
	n.stack.Close()
	n.core.Stop()
}

// StartGateway exposes exactly overlay TCP/443 and forwards opaque TLS bytes to
// one loopback listener belonging to the application. No caller-supplied IP,
// LAN route or public OS listener exists. TLS and authorization terminate there.
func (n *Node) StartGateway(localPort int) error {
	if localPort < 1 || localPort > 65535 {
		return errors.New("invalid local port")
	}
	n.mu.Lock()
	defer n.mu.Unlock()
	if n.closed || n.listener != nil {
		return errors.New("gateway unavailable")
	}
	listener, err := n.stack.ListenTCP(&net.TCPAddr{IP: n.core.Address(), Port: 443})
	if err != nil {
		return err
	}
	n.listener = listener
	go func() {
		slots := make(chan struct{}, 16)
		for {
			incoming, err := listener.Accept()
			if err != nil {
				return
			}
			select {
			case slots <- struct{}{}:
			default:
				incoming.Close()
				continue
			}
			go func() {
				defer func() { <-slots; incoming.Close() }()
				target, err := net.DialTimeout("tcp4", net.JoinHostPort("127.0.0.1", strconv.Itoa(localPort)), 5*time.Second)
				if err != nil {
					return
				}
				defer target.Close()
				incoming.SetDeadline(time.Now().Add(10 * time.Minute))
				target.SetDeadline(time.Now().Add(10 * time.Minute))
				done := make(chan struct{}, 1)
				go func() { io.Copy(target, incoming); done <- struct{}{} }()
				io.Copy(incoming, target)
				target.Close()
				incoming.Close()
				<-done
			}()
		}
	}()
	return nil
}

type Session struct {
	node     *Node
	endpoint string
	client   *http.Client
	cancel   context.CancelFunc
	ctx      context.Context
}

func (n *Node) NewSession(address string, port int, pin string) (*Session, error) {
	ip := net.ParseIP(address)
	expected, err := hex.DecodeString(pin)
	if ip == nil || ip.To4() != nil || ip.To16()[0] != 2 || port != 443 || err != nil || len(expected) != 32 {
		return nil, errors.New("invalid enrolled destination")
	}
	endpoint := net.JoinHostPort(ip.String(), strconv.Itoa(port))
	ctx, cancel := context.WithCancel(context.Background())
	transport := &http.Transport{
		Proxy: nil,
		DialContext: func(ctx context.Context, network, target string) (net.Conn, error) {
			if target != endpoint || network != "tcp" {
				return nil, errors.New("destination denied")
			}
			return n.stack.DialContext(ctx, "tcp", endpoint)
		},
		// An exact certificate enrolled by physical QR is the trust anchor. This
		// replaces ambient CA/hostname trust; verification MUST never be optional.
		TLSClientConfig: &tls.Config{MinVersion: tls.VersionTLS12, InsecureSkipVerify: true,
			VerifyConnection: func(state tls.ConnectionState) error {
				if len(state.PeerCertificates) == 0 {
					return errors.New("missing certificate")
				}
				cert := state.PeerCertificates[0]
				digest := sha256.Sum256(cert.Raw)
				if subtle.ConstantTimeCompare(digest[:], expected) != 1 || time.Now().Before(cert.NotBefore) || time.Now().After(cert.NotAfter) {
					return errors.New("enrolled server identity verification failed")
				}
				return nil
			},
		},
		TLSHandshakeTimeout: 10 * time.Second, ResponseHeaderTimeout: 30 * time.Second,
		MaxIdleConnsPerHost: 4,
	}
	s := &Session{node: n, endpoint: endpoint, ctx: ctx, cancel: cancel,
		client: &http.Client{Transport: transport, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}}
	n.mu.Lock()
	defer n.mu.Unlock()
	if n.closed {
		cancel()
		return nil, errors.New("transport stopped")
	}
	n.sessions[s] = true
	return s, nil
}

func (s *Session) Close() {
	s.cancel()
	s.client.CloseIdleConnections()
	s.node.mu.Lock()
	delete(s.node.sessions, s)
	s.node.mu.Unlock()
}

func allowedPath(path string) bool {
	if path == "/health" {
		return true
	}
	if !strings.HasPrefix(path, "/api/v1/") || strings.ContainsAny(path, "?#\\") || strings.Contains(path, "..") {
		return false
	}
	return path != "/api/v1/powershell"
}

type Response struct {
	Status  int
	Headers string
	Body    []byte
}

func (s *Session) Request(method, path, headersJSON string, body []byte, timeoutSeconds int) (*Response, error) {
	if !allowedPath(path) || (method != "GET" && method != "POST" && method != "PUT" && method != "DELETE") || len(body) > maxBody {
		return nil, errors.New("request denied")
	}
	if timeoutSeconds < 1 || timeoutSeconds > 240 {
		return nil, errors.New("invalid timeout")
	}
	ctx, cancel := context.WithTimeout(s.ctx, time.Duration(timeoutSeconds)*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, method, "https://"+s.endpoint+path, bytes.NewReader(body))
	if err != nil {
		return nil, err
	}
	var headers map[string]string
	if err = json.Unmarshal([]byte(headersJSON), &headers); err != nil {
		return nil, err
	}
	for name, value := range headers {
		req.Header.Set(name, value)
	}
	resp, err := s.client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	payload, err := io.ReadAll(io.LimitReader(resp.Body, maxBody+1))
	if err != nil {
		return nil, err
	}
	if len(payload) > maxBody {
		return nil, errors.New("response too large")
	}
	flat := make(map[string]string)
	for key := range resp.Header {
		flat[key] = resp.Header.Get(key)
	}
	encoded, _ := json.Marshal(flat)
	return &Response{Status: resp.StatusCode, Headers: string(encoded), Body: payload}, nil
}

type EventListener interface {
	OnMessage(string)
	OnClosed(string)
}
type EventStream struct {
	conn   *websocket.Conn
	ctx    context.Context
	cancel context.CancelFunc
}

func (s *Session) OpenEvents(headersJSON string, listener EventListener) (*EventStream, error) {
	var headers map[string]string
	if err := json.Unmarshal([]byte(headersJSON), &headers); err != nil {
		return nil, err
	}
	h := http.Header{}
	for key, value := range headers {
		h.Set(key, value)
	}
	ctx, cancel := context.WithCancel(s.ctx)
	deadline, done := context.WithTimeout(ctx, 15*time.Second)
	defer done()
	conn, _, err := websocket.Dial(deadline, "wss://"+s.endpoint+"/api/v1/events", &websocket.DialOptions{HTTPClient: s.client, HTTPHeader: h})
	if err != nil {
		cancel()
		return nil, err
	}
	conn.SetReadLimit(2 * 1024 * 1024)
	stream := &EventStream{conn: conn, ctx: ctx, cancel: cancel}
	go func() {
		defer stream.Close()
		for {
			_, data, err := conn.Read(ctx)
			if err != nil {
				listener.OnClosed("connection closed")
				return
			}
			listener.OnMessage(string(data))
		}
	}()
	return stream, nil
}
func (e *EventStream) Send(message string) error {
	if len(message) > 4096 {
		return errors.New("message too large")
	}
	ctx, cancel := context.WithTimeout(e.ctx, 10*time.Second)
	defer cancel()
	return e.conn.Write(ctx, websocket.MessageText, []byte(message))
}
func (e *EventStream) Close() { e.cancel(); e.conn.CloseNow() }
