package yggtransport

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"github.com/coder/websocket"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
	"time"
)

type testEvents struct{ messages chan string }

func (e *testEvents) OnMessage(message string) { e.messages <- message }
func (e *testEvents) OnClosed(reason string)   {}

func testNode(t *testing.T) *Node {
	t.Helper()
	identity, err := GenerateIdentity()
	if err != nil {
		t.Fatal(err)
	}
	node, err := NewNode(identity, "[]")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(node.Stop)
	return node
}
func TestIdentityPersists(t *testing.T) {
	identity, err := GenerateIdentity()
	if err != nil {
		t.Fatal(err)
	}
	a, err := NewNode(identity, "[]")
	if err != nil {
		t.Fatal(err)
	}
	address := a.Address()
	a.Stop()
	b, err := NewNode(identity, "[]")
	if err != nil {
		t.Fatal(err)
	}
	defer b.Stop()
	if b.Address() != address {
		t.Fatal("identity changed after restart")
	}
	if _, err = NewNode("{}", "[]"); err == nil {
		t.Fatal("missing identity accepted")
	}
}
func TestRejectGenericDestinations(t *testing.T) {
	n := testNode(t)
	pin := strings.Repeat("a", 64)
	for _, host := range []string{"127.0.0.1", "192.168.0.1", "::1", "example.invalid"} {
		if _, err := n.NewSession(host, 443, pin); err == nil {
			t.Fatal("non-overlay destination accepted")
		}
	}
	if _, err := n.NewSession(n.Address(), 22, pin); err == nil {
		t.Fatal("arbitrary port accepted")
	}
	if allowedPath("/api/v1/powershell") || allowedPath("//example.invalid") || allowedPath("/api/v1/../admin") {
		t.Fatal("generic endpoint accepted")
	}
}
func TestRealUserspaceHTTPSAndPin(t *testing.T) {
	// Two real overlay nodes connected only by a local synthetic TCP peer. This
	// proves netstack/TLS routing, not public/community or mobile-network access.
	a, b := testNode(t), testNode(t)
	listenURL, _ := url.Parse("tcp://127.0.0.1:0")
	peer, err := a.core.Listen(listenURL, "")
	if err != nil {
		t.Fatal(err)
	}
	targetURL, _ := url.Parse("tcp://" + peer.Addr().String())
	if err = b.core.CallPeer(targetURL, ""); err != nil {
		t.Fatal(err)
	}
	local := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/api/v1/events" {
			conn, err := websocket.Accept(w, r, nil)
			if err != nil {
				return
			}
			defer conn.CloseNow()
			for {
				kind, message, err := conn.Read(context.Background())
				if err != nil {
					return
				}
				if conn.Write(context.Background(), kind, message) != nil {
					return
				}
			}
		}
		if r.URL.Path == "/api/v1/redirect" {
			http.Redirect(w, r, "https://example.invalid", http.StatusFound)
			return
		}
		io.Copy(w, r.Body)
	}))
	defer local.Close()
	endpoint, _ := url.Parse(local.URL)
	_, port, _ := net.SplitHostPort(endpoint.Host)
	portNumber := local.Listener.Addr().(*net.TCPAddr).Port
	if port == "" {
		t.Fatal("missing port")
	}
	if err = a.StartGateway(portNumber); err != nil {
		t.Fatal(err)
	}
	digest := sha256.Sum256(local.Certificate().Raw)
	session, err := b.NewSession(a.Address(), 443, hex.EncodeToString(digest[:]))
	if err != nil {
		t.Fatal(err)
	}
	defer session.Close()
	payload := []byte(strings.Repeat("synthetic content ", 65536))
	var result *Response
	for deadline := time.Now().Add(30 * time.Second); time.Now().Before(deadline); {
		result, err = session.Request("POST", "/api/v1/tasks", "{}", payload, 5)
		if err == nil {
			break
		}
		time.Sleep(100 * time.Millisecond)
	}
	if err != nil {
		t.Fatal(err)
	}
	if result.Status != 200 || string(result.Body) != string(payload) {
		t.Fatal("payload did not survive userspace TLS")
	}
	result, err = session.Request("GET", "/api/v1/redirect", "{}", nil, 5)
	if err != nil || result.Status != 302 {
		t.Fatal("redirect was followed or failed", err)
	}
	listener := &testEvents{messages: make(chan string, 1)}
	stream, err := session.OpenEvents("{}", listener)
	if err != nil {
		t.Fatal(err)
	}
	if err = stream.Send("snapshot"); err != nil {
		t.Fatal(err)
	}
	select {
	case message := <-listener.messages:
		if message != "snapshot" {
			t.Fatal("event mismatch")
		}
	case <-time.After(5 * time.Second):
		t.Fatal("event timeout")
	}
	stream.Close()
	wrong, err := b.NewSession(a.Address(), 443, strings.Repeat("a", 64))
	if err != nil {
		t.Fatal(err)
	}
	defer wrong.Close()
	if _, err = wrong.Request("GET", "/health", "{}", nil, 5); err == nil {
		t.Fatal("wrong certificate accepted")
	}
	session.Close()
	if _, err = session.Request("POST", "/api/v1/tasks", "{}", payload, 5); err == nil {
		t.Fatal("closed session accepted request")
	}
}
