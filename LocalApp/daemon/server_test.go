//go:build darwin

package main

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestHTTPAPIEndpoints(t *testing.T) {
	logger := NewRingLogger()
	mgr := NewTunnelManager(logger)
	handler := newHTTPHandler(mgr, logger)

	// 1. Health endpoint
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/v1/health", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("health status = %d, want 200", rec.Code)
	}
	var health healthResponse
	if err := json.NewDecoder(rec.Body).Decode(&health); err != nil {
		t.Fatalf("decode health: %v", err)
	}
	if !health.OK || health.Version != daemonVersion {
		t.Fatalf("unexpected health payload: %+v", health)
	}

	// 2. Status endpoint (inactive)
	rec2 := httptest.NewRecorder()
	handler.ServeHTTP(rec2, httptest.NewRequest(http.MethodGet, "/v1/status", nil))
	if rec2.Code != http.StatusOK {
		t.Fatalf("status code = %d, want 200", rec2.Code)
	}
	var status StatusResponse
	if err := json.NewDecoder(rec2.Body).Decode(&status); err != nil {
		t.Fatalf("decode status: %v", err)
	}
	if status.Active {
		t.Fatalf("expected inactive status, got active")
	}

	// 3. Up endpoint rejects malformed config cleanly with 500 + JSON error
	badReq, _ := json.Marshal(upRequest{Name: "bad", Config: "[Interface]\n"})
	rec3 := httptest.NewRecorder()
	handler.ServeHTTP(rec3, httptest.NewRequest(http.MethodPost, "/v1/up", bytes.NewReader(badReq)))
	if rec3.Code != http.StatusInternalServerError {
		t.Fatalf("expected 500 for invalid config, got %d", rec3.Code)
	}
	var errResp errorResponse
	if err := json.NewDecoder(rec3.Body).Decode(&errResp); err != nil || errResp.Error == "" {
		t.Fatalf("expected JSON error message, got %+v (err=%v)", errResp, err)
	}

	// 4. Down endpoint is idempotent
	rec4 := httptest.NewRecorder()
	handler.ServeHTTP(rec4, httptest.NewRequest(http.MethodPost, "/v1/down", nil))
	if rec4.Code != http.StatusOK {
		t.Fatalf("down status = %d, want 200", rec4.Code)
	}

	// 5. Logs endpoint returns recorded entries
	rec5 := httptest.NewRecorder()
	handler.ServeHTTP(rec5, httptest.NewRequest(http.MethodGet, "/v1/logs?since=0", nil))
	if rec5.Code != http.StatusOK {
		t.Fatalf("logs status = %d, want 200", rec5.Code)
	}
	var logs logsResponse
	if err := json.NewDecoder(rec5.Body).Decode(&logs); err != nil {
		t.Fatalf("decode logs: %v", err)
	}
	if len(logs.Entries) == 0 {
		t.Fatalf("expected at least 1 log entry from failed /v1/up")
	}
}
