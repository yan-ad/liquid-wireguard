//go:build darwin

package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"strconv"
	"syscall"
	"time"

	"golang.org/x/sys/unix"
)

const (
	defaultSocketPath = "/var/run/liquid-wireguard/control.sock"
	maxBodyBytes      = 1 << 20 // 1 MiB
)

type upRequest struct {
	Name   string `json:"name"`
	Config string `json:"config"`
}

type healthResponse struct {
	OK          bool   `json:"ok"`
	Version     string `json:"version"`
	WGGoVersion string `json:"wg_go_version"`
	PID         int    `json:"pid"`
}

type logsResponse struct {
	Entries []LogEntry `json:"entries"`
}

type errorResponse struct {
	Error string `json:"error"`
}

type peerAuthListener struct {
	net.Listener
	allowedUID int // -1 means allow any UID that can open the socket
	logger     *RingLogger
}

func (l *peerAuthListener) Accept() (net.Conn, error) {
	for {
		c, err := l.Listener.Accept()
		if err != nil {
			return nil, err
		}
		if l.allowedUID < 0 {
			return c, nil
		}
		if !l.isAuthorized(c) {
			_ = c.Close()
			continue
		}
		return c, nil
	}
}

func (l *peerAuthListener) isAuthorized(c net.Conn) bool {
	uc, ok := c.(*net.UnixConn)
	if !ok {
		return false
	}
	raw, err := uc.SyscallConn()
	if err != nil {
		return false
	}
	var (
		cred    *unix.Xucred
		credErr error
	)
	if err := raw.Control(func(fd uintptr) {
		cred, credErr = unix.GetsockoptXucred(int(fd), unix.SOL_LOCAL, unix.LOCAL_PEERCRED)
	}); err != nil || credErr != nil || cred == nil {
		l.logger.Errorf("Rejected Unix socket client: peer credential lookup failed")
		return false
	}
	uid := int(cred.Uid)
	if uid == 0 || uid == l.allowedUID {
		return true
	}
	l.logger.Errorf("Rejected unauthorized Unix socket connection from uid=%d (expected 0 or %d)", uid, l.allowedUID)
	return false
}

func newHTTPHandler(mgr *TunnelManager, logger *RingLogger) http.Handler {
	mux := http.NewServeMux()

	mux.HandleFunc("GET /v1/health", func(w http.ResponseWriter, _ *http.Request) {
		writeJSON(w, http.StatusOK, healthResponse{
			OK:          true,
			Version:     daemonVersion,
			WGGoVersion: mgr.WGGoVersion(),
			PID:         os.Getpid(),
		})
	})

	mux.HandleFunc("GET /v1/status", func(w http.ResponseWriter, _ *http.Request) {
		writeJSON(w, http.StatusOK, mgr.Status())
	})

	mux.HandleFunc("POST /v1/up", func(w http.ResponseWriter, r *http.Request) {
		defer r.Body.Close()
		var req upRequest
		dec := json.NewDecoder(io.LimitReader(r.Body, maxBodyBytes))
		if err := dec.Decode(&req); err != nil {
			writeJSON(w, http.StatusBadRequest, errorResponse{Error: "invalid request JSON: " + err.Error()})
			return
		}
		status, err := mgr.Up(r.Context(), req.Name, req.Config)
		if err != nil {
			logger.Errorf("Tunnel activation failed for %q: %v", req.Name, err)
			writeJSON(w, http.StatusInternalServerError, errorResponse{Error: err.Error()})
			return
		}
		writeJSON(w, http.StatusOK, status)
	})

	mux.HandleFunc("POST /v1/down", func(w http.ResponseWriter, _ *http.Request) {
		mgr.Down()
		writeJSON(w, http.StatusOK, mgr.Status())
	})

	mux.HandleFunc("GET /v1/logs", func(w http.ResponseWriter, r *http.Request) {
		var since uint64
		if rawSince := r.URL.Query().Get("since"); rawSince != "" {
			if parsed, err := strconv.ParseUint(rawSince, 10, 64); err == nil {
				since = parsed
			}
		}
		writeJSON(w, http.StatusOK, logsResponse{
			Entries: logger.Since(since),
		})
	})

	return mux
}

func writeJSON(w http.ResponseWriter, code int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(code)
	_ = json.NewEncoder(w).Encode(v)
}

func main() {
	var (
		socketPath = flag.String("socket", defaultSocketPath, "Unix domain socket path")
		allowedUID = flag.Int("uid", -1, "Allowed client UID (in addition to root; -1 disables UID filter)")
		socketGID  = flag.Int("gid", -1, "Group ID to chown socket directory and socket (-1 leaves default)")
	)
	flag.Parse()

	logger := NewRingLogger()
	mgr := NewTunnelManager(logger)

	sockDir := filepath.Dir(*socketPath)
	if err := os.MkdirAll(sockDir, 0o750); err != nil {
		fmt.Fprintf(os.Stderr, "failed to create socket dir %s: %v\n", sockDir, err)
		os.Exit(1)
	}
	if *allowedUID >= 0 || *socketGID >= 0 {
		uid := 0
		gid := *socketGID
		if err := os.Chown(sockDir, uid, gid); err != nil {
			logger.Debugf("chown socket dir skipped: %v", err)
		}
	}
	_ = os.Chmod(sockDir, 0o750)
	_ = os.Remove(*socketPath)

	rawListener, err := net.Listen("unix", *socketPath)
	if err != nil {
		fmt.Fprintf(os.Stderr, "failed to listen on %s: %v\n", *socketPath, err)
		os.Exit(1)
	}
	if *socketGID >= 0 {
		if err := os.Chown(*socketPath, 0, *socketGID); err != nil {
			logger.Debugf("chown socket skipped: %v", err)
		}
	}
	if err := os.Chmod(*socketPath, 0o660); err != nil {
		fmt.Fprintf(os.Stderr, "failed to chmod %s: %v\n", *socketPath, err)
		os.Exit(1)
	}

	listener := &peerAuthListener{
		Listener:   rawListener,
		allowedUID: *allowedUID,
		logger:     logger,
	}

	srv := &http.Server{
		Handler:           newHTTPHandler(mgr, logger),
		ReadHeaderTimeout: 10 * time.Second,
	}

	sigCh := make(chan os.Signal, 2)
	signal.Notify(sigCh, syscall.SIGINT, syscall.SIGTERM)

	go func() {
		sig := <-sigCh
		logger.Infof("Received signal %s; shutting down daemon", sig)
		mgr.Down()
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = srv.Shutdown(ctx)
		_ = os.Remove(*socketPath)
	}()

	logger.Infof("liquid-wg-daemon %s listening on %s (wireguard-go %s)", daemonVersion, *socketPath, mgr.WGGoVersion())
	if err := srv.Serve(listener); err != nil && !errors.Is(err, http.ErrServerClosed) {
		logger.Errorf("HTTP server error: %v", err)
		mgr.Down()
		os.Exit(1)
	}
}
