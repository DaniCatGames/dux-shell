// Package shellsocket opens one-shot private unix sockets a command hands to the running shell.
package shellsocket

import (
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
)

type Listener struct {
	listener *net.UnixListener
	path     string
}

// Listen creates <name>-<pid>-<token>.sock in the DMS runtime directory.
func Listen(name string) (*Listener, error) {
	dir := filepath.Join(utils.RuntimeDir(), "dms")
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return nil, fmt.Errorf("create %s socket dir: %w", name, err)
	}

	token := make([]byte, 8)
	if _, err := rand.Read(token); err != nil {
		return nil, fmt.Errorf("generate %s socket token: %w", name, err)
	}
	path := filepath.Join(dir, fmt.Sprintf("%s-%d-%s.sock", name, os.Getpid(), hex.EncodeToString(token)))

	addr, err := net.ResolveUnixAddr("unix", path)
	if err != nil {
		return nil, fmt.Errorf("resolve %s socket address: %w", name, err)
	}
	listener, err := net.ListenUnix("unix", addr)
	if err != nil {
		return nil, fmt.Errorf("listen on %s socket: %w", name, err)
	}
	if err := os.Chmod(path, 0o600); err != nil {
		listener.Close()
		os.Remove(path)
		return nil, fmt.Errorf("chmod %s socket: %w", name, err)
	}

	return &Listener{listener: listener, path: path}, nil
}

func (l *Listener) Path() string { return l.path }

func (l *Listener) Close() {
	l.listener.Close()
	os.Remove(l.path)
}

func (l *Listener) Accept(timeout time.Duration) (*net.UnixConn, error) {
	if err := l.listener.SetDeadline(time.Now().Add(timeout)); err != nil {
		return nil, err
	}
	return l.listener.AcceptUnix()
}
