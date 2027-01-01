package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net"
	"testing"
	"time"
)

// pickerPeer stands in for the shell: it connects, reads the request and hands both to answer.
func pickerPeer(t *testing.T, answer func(conn net.Conn, request string)) func(string) error {
	t.Helper()
	return func(path string) error {
		conn, err := net.Dial("unix", path)
		if err != nil {
			return err
		}
		go func() {
			defer conn.Close()
			request, _ := bufio.NewReader(conn).ReadString('\n')
			answer(conn, request)
		}()
		return nil
	}
}

func TestSharePickerReply(t *testing.T) {
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
	var got string
	reply, err := askSharePicker(t.Context(), json.RawMessage(`{"types":["monitor"]}`), pickerPeer(t, func(conn net.Conn, request string) {
		got = request
		_, _ = conn.Write([]byte(`{"selections":[{"kind":"monitor","output":"DP-1"}]}` + "\n"))
	}))
	if err != nil {
		t.Fatal(err)
	}
	if got != `{"types":["monitor"]}`+"\n" {
		t.Errorf("request = %q", got)
	}
	if string(reply) != `{"selections":[{"kind":"monitor","output":"DP-1"}]}` {
		t.Errorf("reply = %s", reply)
	}
}

func TestSharePickerFallback(t *testing.T) {
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
	_, err := askSharePicker(t.Context(), json.RawMessage(`{}`), func(string) error { return errors.New("no shell") })
	if !errors.Is(err, errPickerUnavailable) {
		t.Errorf("unreachable shell: err = %v, want errPickerUnavailable", err)
	}

	_, err = askSharePicker(t.Context(), json.RawMessage(`{}`), pickerPeer(t, func(net.Conn, string) {}))
	if err == nil || errors.Is(err, errPickerUnavailable) {
		t.Errorf("picker closed: err = %v, want a cancel without fallback", err)
	}
}

func TestSharePickerCancel(t *testing.T) {
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
	ctx, cancel := context.WithCancel(t.Context())
	closed := make(chan struct{})
	_, err := askSharePicker(ctx, json.RawMessage(`{}`), pickerPeer(t, func(conn net.Conn, _ string) {
		cancel()
		_ = conn.SetReadDeadline(time.Now().Add(5 * time.Second))
		if _, err := conn.Read(make([]byte, 1)); errors.Is(err, io.EOF) {
			close(closed)
		}
	}))
	if err == nil {
		t.Fatal("cancelled request returned a reply")
	}
	select {
	case <-closed:
	case <-time.After(6 * time.Second):
		t.Fatal("picker was not told about the cancel")
	}
}
