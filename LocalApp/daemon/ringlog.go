package main

import (
	"fmt"
	"os"
	"strings"
	"sync"
	"time"

	"golang.zx2c4.com/wireguard/device"
)

const maxRingLogEntries = 4096

// LogEntry represents one structured daemon/wireguard-go log record.
type LogEntry struct {
	Seq       uint64 `json:"seq"`
	Timestamp string `json:"timestamp"`
	Level     string `json:"level"`
	Message   string `json:"message"`
}

// RingLogger stores recent log entries in memory and mirrors them to stderr.
type RingLogger struct {
	mu      sync.Mutex
	entries []LogEntry
	nextSeq uint64
}

func NewRingLogger() *RingLogger {
	return &RingLogger{
		entries: make([]LogEntry, 0, 256),
		nextSeq: 1,
	}
}

func (l *RingLogger) Logf(level, format string, args ...any) {
	msg := strings.TrimSpace(fmt.Sprintf(format, args...))
	if msg == "" {
		return
	}
	now := time.Now().Format("2006-01-02 15:04:05.000")

	l.mu.Lock()
	entry := LogEntry{
		Seq:       l.nextSeq,
		Timestamp: now,
		Level:     level,
		Message:   msg,
	}
	l.nextSeq++
	if len(l.entries) >= maxRingLogEntries {
		// Drop oldest 10% to avoid shifting on every write.
		drop := maxRingLogEntries / 10
		copy(l.entries, l.entries[drop:])
		l.entries = l.entries[:len(l.entries)-drop]
	}
	l.entries = append(l.entries, entry)
	l.mu.Unlock()

	fmt.Fprintf(os.Stderr, "%s [%s] %s\n", now, level, msg)
}

func (l *RingLogger) Infof(format string, args ...any) {
	l.Logf("INFO", format, args...)
}

func (l *RingLogger) Debugf(format string, args ...any) {
	l.Logf("DEBUG", format, args...)
}

func (l *RingLogger) Errorf(format string, args ...any) {
	l.Logf("ERROR", format, args...)
}

func (l *RingLogger) Since(seq uint64) []LogEntry {
	l.mu.Lock()
	defer l.mu.Unlock()

	out := make([]LogEntry, 0)
	for _, entry := range l.entries {
		if entry.Seq > seq {
			out = append(out, entry)
		}
	}
	return out
}

func (l *RingLogger) WireGuardLogger(prefix string) *device.Logger {
	return &device.Logger{
		Verbosef: func(format string, args ...any) {
			l.Debugf("%s: "+format, append([]any{prefix}, args...)...)
		},
		Errorf: func(format string, args ...any) {
			l.Errorf("%s: "+format, append([]any{prefix}, args...)...)
		},
	}
}
