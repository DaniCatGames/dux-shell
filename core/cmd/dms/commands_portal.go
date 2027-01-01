package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"syscall"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/qsipc"
	"github.com/duxlabs-dev/dux-shell/core/internal/shellsocket"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
	"github.com/spf13/cobra"
)

const (
	portalConnectTimeout = 5 * time.Second
	portalMaxRequest     = 1 << 20
)

var (
	errPickerUnavailable = errors.New("DMS share picker unavailable")

	portalFallback string

	stockSharePickers = []string{
		"/usr/lib/umbriel-share-picker",
		"/usr/libexec/umbriel-share-picker",
		"/usr/local/lib/umbriel-share-picker",
		"/usr/local/libexec/umbriel-share-picker",
		"umbriel-share-picker",
	}
)

var portalScreencastCmd = &cobra.Command{
	Use:   "portal-screencast",
	Short: "Screen share picker for xdg-desktop-portal-umbriel",
	Long: `Read a share request from stdin, show the DMS share picker,
and print the chosen sources to stdout.

To use it, run "dms config share-picker <compositor> enable"
If the shell cannot show the picker, the one shipped with the portal is used.`,
	Args: cobra.NoArgs,
	Run: func(cmd *cobra.Command, args []string) {
		os.Exit(runPortalScreencast())
	},
}

func init() {
	portalScreencastCmd.Flags().StringVar(&portalFallback, "fallback", "", "Shell command of the picker to run when the shell is unavailable (default: the portal's own)")
}

func runPortalScreencast() int {
	// The portal blocks SIGTERM in its children and cancels with it; Notify unblocks it.
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGTERM, syscall.SIGINT)
	defer stop()

	input, err := io.ReadAll(io.LimitReader(os.Stdin, portalMaxRequest))
	if err != nil {
		log.Errorf("Error reading share request: %v", err)
		return 1
	}
	var request bytes.Buffer
	if err := json.Compact(&request, input); err != nil {
		log.Errorf("Invalid share request: %v", err)
		return 1
	}

	reply, err := askSharePicker(ctx, request.Bytes(), openSharePicker)
	switch {
	case ctx.Err() != nil:
		return 1
	case errors.Is(err, errPickerUnavailable):
		log.Warnf("%v, using the fallback picker", err)
		return runStockSharePicker(ctx, input)
	case err != nil:
		log.Errorf("Share picker closed without an answer: %v", err)
		return 1
	}
	fmt.Println(string(reply))
	return 0
}

func openSharePicker(socketPath string) error {
	pid, ok := shellApp.SessionPID()
	if !ok {
		return errors.New("shell is not running")
	}
	result, _, err := qsipc.Call(qsipc.SocketPathForPID(pid), "portal", "screencast", []string{socketPath})
	if err != nil {
		return err
	}
	if result != "SHARE_PICKER_OPENED" {
		return errors.New(result)
	}
	return nil
}

func askSharePicker(ctx context.Context, request json.RawMessage, open func(socketPath string) error) (json.RawMessage, error) {
	sess, err := shellsocket.Listen("share")
	if err != nil {
		return nil, fmt.Errorf("%w: %w", errPickerUnavailable, err)
	}
	defer sess.Close()
	defer context.AfterFunc(ctx, sess.Close)()

	if err := open(sess.Path()); err != nil {
		return nil, fmt.Errorf("%w: %w", errPickerUnavailable, err)
	}
	conn, err := sess.Accept(portalConnectTimeout)
	if err != nil {
		return nil, fmt.Errorf("%w: %w", errPickerUnavailable, err)
	}
	defer conn.Close()
	defer context.AfterFunc(ctx, func() { conn.Close() })()

	if err := json.NewEncoder(conn).Encode(request); err != nil {
		return nil, err
	}
	var reply json.RawMessage
	if err := json.NewDecoder(conn).Decode(&reply); err != nil {
		return nil, err
	}
	return reply, nil
}

func fallbackSharePicker(ctx context.Context) *exec.Cmd {
	if portalFallback != "" {
		cmd := exec.CommandContext(ctx, "/bin/sh", "-c", portalFallback)
		// Killing only the shell would leave the picker it started on screen.
		cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
		cmd.Cancel = func() error { return syscall.Kill(-cmd.Process.Pid, syscall.SIGKILL) }
		return cmd
	}

	candidates := stockSharePickers
	// The portal installs its picker next to itself, which finds it on Nix.
	if portal := utils.SessionDBusServiceExecutable(umbrielPortalBus); portal != "" {
		candidates = append([]string{filepath.Join(filepath.Dir(portal), "umbriel-share-picker")}, candidates...)
	}
	for _, candidate := range candidates {
		if path, err := exec.LookPath(candidate); err == nil {
			return exec.CommandContext(ctx, path)
		}
	}
	return nil
}

func runStockSharePicker(ctx context.Context, input []byte) int {
	cmd := fallbackSharePicker(ctx)
	if cmd == nil {
		log.Error("No stock share picker found, set one with --fallback")
		return 1
	}

	cmd.Stdin = bytes.NewReader(input)
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	if err := cmd.Run(); err != nil {
		log.Errorf("Fallback share picker failed: %v", err)
		return 1
	}
	return 0
}
