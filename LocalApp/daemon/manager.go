//go:build darwin

package main

import (
	"context"
	"fmt"
	"net"
	"net/netip"
	"runtime/debug"
	"strings"
	"sync"
	"time"

	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun"
)

const daemonVersion = "2.0.0-local"

type activeTunnel struct {
	name      string
	ifName    string
	startedAt time.Time
	dev       *device.Device
	routes    *RouteState
	dns       *DNSState
}

// StatusResponse is returned by GET /v1/status and POST /v1/up.
type StatusResponse struct {
	Active        bool   `json:"active"`
	TunnelName    string `json:"tunnel_name,omitempty"`
	InterfaceName string `json:"interface_name,omitempty"`
	StartedAt     string `json:"started_at,omitempty"`
	UAPI          string `json:"uapi,omitempty"`
	WGGoVersion   string `json:"wg_go_version"`
}

// TunnelManager coordinates the lifecycle of the active userspace WireGuard tunnel.
type TunnelManager struct {
	mu      sync.Mutex
	active  *activeTunnel
	logger  *RingLogger
	wgGoVer string
}

func NewTunnelManager(logger *RingLogger) *TunnelManager {
	return &TunnelManager{
		logger:  logger,
		wgGoVer: detectWireGuardGoVersion(),
	}
}

func (m *TunnelManager) WGGoVersion() string {
	return m.wgGoVer
}

func (m *TunnelManager) Status() StatusResponse {
	m.mu.Lock()
	defer m.mu.Unlock()

	resp := StatusResponse{
		Active:      false,
		WGGoVersion: m.wgGoVer,
	}
	if m.active == nil {
		return resp
	}

	resp.Active = true
	resp.TunnelName = m.active.name
	resp.InterfaceName = m.active.ifName
	resp.StartedAt = m.active.startedAt.UTC().Format(time.RFC3339)

	if uapi, err := m.active.dev.IpcGet(); err == nil {
		resp.UAPI = uapi
	}
	return resp
}

func (m *TunnelManager) Up(ctx context.Context, name, rawConfig string) (StatusResponse, error) {
	cfg, err := ParseWgQuickConfig(name, rawConfig)
	if err != nil {
		return StatusResponse{}, fmt.Errorf("invalid tunnel configuration: %w", err)
	}
	if cfg.Name == "" {
		cfg.Name = "WireGuard"
	}

	for _, warn := range cfg.Warnings {
		m.logger.Infof("Tunnel %q: %s", cfg.Name, warn)
	}

	m.mu.Lock()
	defer m.mu.Unlock()

	// Tear down any existing tunnel before resolving endpoints so resolution uses the clean host network.
	if m.active != nil {
		m.teardownLocked()
	}

	// Resolve all peer endpoints before installing VPN routes or DNS overrides.
	resolvedMap := make(map[int]netip.AddrPort, len(cfg.Peers))
	endpointIPs := make([]netip.Addr, 0, len(cfg.Peers))
	for i, peer := range cfg.Peers {
		if !peer.HasEndpoint {
			continue
		}
		addrPort, err := resolveEndpoint(ctx, peer.EndpointHost, peer.EndpointPort)
		if err != nil {
			return StatusResponse{}, fmt.Errorf("failed to resolve endpoint %s:%d: %w", peer.EndpointHost, peer.EndpointPort, err)
		}
		resolvedMap[i] = addrPort
		endpointIPs = append(endpointIPs, addrPort.Addr())
		m.logger.Debugf("Resolved peer %d endpoint %s:%d -> %s", i, peer.EndpointHost, peer.EndpointPort, addrPort)
	}

	mtu := cfg.EffectiveMTU()
	tunDev, err := tun.CreateTUN("utun", mtu)
	if err != nil {
		return StatusResponse{}, fmt.Errorf("failed to create utun interface: %w", err)
	}

	ifName, err := tunDev.Name()
	if err != nil {
		_ = tunDev.Close()
		return StatusResponse{}, fmt.Errorf("failed to read utun interface name: %w", err)
	}

	m.logger.Infof("Starting tunnel %q on %s (wireguard-go %s)", cfg.Name, ifName, m.wgGoVer)

	dev := device.NewDevice(tunDev, conn.NewStdNetBind(), m.logger.WireGuardLogger(ifName))
	if err := dev.IpcSet(cfg.BuildUAPI(resolvedMap)); err != nil {
		dev.Close()
		return StatusResponse{}, fmt.Errorf("failed to apply WireGuard configuration: %w", err)
	}
	if err := dev.Up(); err != nil {
		dev.Close()
		return StatusResponse{}, fmt.Errorf("failed to bring up WireGuard device: %w", err)
	}

	if err := ConfigureInterface(ifName, cfg, m.logger); err != nil {
		dev.Close()
		return StatusResponse{}, err
	}

	routes, err := ApplyRoutes(ifName, cfg, endpointIPs, m.logger)
	if err != nil {
		dev.Close()
		return StatusResponse{}, err
	}

	dnsState, err := ApplyDNS(cfg, m.logger)
	if err != nil {
		routes.Restore(m.logger)
		dev.Close()
		return StatusResponse{}, err
	}

	// Send initial keepalives/handshakes if configured.
	dev.SendKeepalivesToPeersWithCurrentKeypair()

	m.active = &activeTunnel{
		name:      cfg.Name,
		ifName:    ifName,
		startedAt: time.Now(),
		dev:       dev,
		routes:    routes,
		dns:       dnsState,
	}

	uapi, _ := dev.IpcGet()
	m.logger.Infof("Tunnel %q is active on %s", cfg.Name, ifName)
	return StatusResponse{
		Active:        true,
		TunnelName:    cfg.Name,
		InterfaceName: ifName,
		StartedAt:     m.active.startedAt.UTC().Format(time.RFC3339),
		UAPI:          uapi,
		WGGoVersion:   m.wgGoVer,
	}, nil
}

func (m *TunnelManager) Down() {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.teardownLocked()
}

func (m *TunnelManager) teardownLocked() {
	if m.active == nil {
		return
	}
	t := m.active
	m.active = nil

	m.logger.Infof("Stopping tunnel %q on %s", t.name, t.ifName)
	t.dns.Restore(m.logger)
	t.routes.Restore(m.logger)
	t.dev.Close()
	m.logger.Infof("Tunnel %q stopped", t.name)
}

func resolveEndpoint(ctx context.Context, host string, port uint16) (netip.AddrPort, error) {
	if addr, err := netip.ParseAddr(host); err == nil {
		return netip.AddrPortFrom(addr.Unmap(), port), nil
	}

	lookupCtx, cancel := context.WithTimeout(ctx, 10*time.Second)
	defer cancel()

	addrs, err := net.DefaultResolver.LookupNetIP(lookupCtx, "ip", host)
	if err != nil {
		return netip.AddrPort{}, err
	}
	if len(addrs) == 0 {
		return netip.AddrPort{}, fmt.Errorf("no IP addresses found for %s", host)
	}

	// Prefer IPv4 when available for broader local gateway compatibility.
	for _, a := range addrs {
		unmapped := a.Unmap()
		if unmapped.Is4() {
			return netip.AddrPortFrom(unmapped, port), nil
		}
	}
	return netip.AddrPortFrom(addrs[0].Unmap(), port), nil
}

func detectWireGuardGoVersion() string {
	info, ok := debug.ReadBuildInfo()
	if !ok {
		return "unknown"
	}
	for _, dep := range info.Deps {
		if dep.Path == "golang.zx2c4.com/wireguard" {
			parts := strings.Split(dep.Version, "-")
			if len(parts) == 3 && len(parts[2]) >= 8 {
				return parts[2][:8]
			}
			return dep.Version
		}
	}
	return "unknown"
}
