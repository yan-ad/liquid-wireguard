package main

import (
	"encoding/base64"
	"encoding/hex"
	"errors"
	"fmt"
	"net"
	"net/netip"
	"strconv"
	"strings"
)

const (
	defaultMTU = 1280
	minMTU     = 576
	maxMTU     = 65535
)

// TunnelConfig represents a parsed wg-quick configuration.
type TunnelConfig struct {
	Name       string
	PrivateKey [32]byte
	ListenPort uint16
	MTU        int
	Addresses  []netip.Prefix
	DNSServers []netip.Addr
	DNSSearch  []string
	Peers      []PeerConfig
	Warnings   []string
}

// PeerConfig represents a parsed [Peer] section.
type PeerConfig struct {
	PublicKey           [32]byte
	PresharedKey        *[32]byte
	AllowedIPs          []netip.Prefix
	EndpointHost        string
	EndpointPort        uint16
	HasEndpoint         bool
	PersistentKeepalive uint16
}

// ParseWgQuickConfig parses a standard wg-quick .conf file into a TunnelConfig.
// Shell hooks (PreUp/PostUp/PreDown/PostDown) are deliberately ignored for security
// since the daemon runs with root privileges.
func ParseWgQuickConfig(name, raw string) (*TunnelConfig, error) {
	cfg := &TunnelConfig{
		Name: strings.TrimSpace(name),
	}

	type sectionKind int
	const (
		sectionNone sectionKind = iota
		sectionInterface
		sectionPeer
	)

	var (
		section         = sectionNone
		sawInterface    = false
		sawPrivateKey   = false
		currentPeer     *PeerConfig
		seenPeerPubKeys = make(map[[32]byte]struct{})
	)

	flushPeer := func() error {
		if currentPeer == nil {
			return nil
		}
		var zero [32]byte
		if currentPeer.PublicKey == zero {
			return errors.New("peer section is missing PublicKey")
		}
		if _, dup := seenPeerPubKeys[currentPeer.PublicKey]; dup {
			return errors.New("duplicate peer PublicKey")
		}
		seenPeerPubKeys[currentPeer.PublicKey] = struct{}{}
		cfg.Peers = append(cfg.Peers, *currentPeer)
		currentPeer = nil
		return nil
	}

	lines := strings.Split(raw, "\n")
	for lineNum, rawLine := range lines {
		line := strings.TrimSpace(stripInlineComment(rawLine))
		if line == "" {
			continue
		}

		if strings.HasPrefix(line, "[") && strings.HasSuffix(line, "]") {
			header := strings.ToLower(strings.TrimSpace(line[1 : len(line)-1]))
			switch header {
			case "interface":
				if err := flushPeer(); err != nil {
					return nil, err
				}
				if sawInterface {
					return nil, fmt.Errorf("line %d: multiple [Interface] sections", lineNum+1)
				}
				sawInterface = true
				section = sectionInterface
			case "peer":
				if err := flushPeer(); err != nil {
					return nil, err
				}
				currentPeer = &PeerConfig{}
				section = sectionPeer
			default:
				return nil, fmt.Errorf("line %d: unrecognized section %q", lineNum+1, line)
			}
			continue
		}

		eqIdx := strings.IndexByte(line, '=')
		if eqIdx < 0 {
			return nil, fmt.Errorf("line %d: invalid key=value entry", lineNum+1)
		}
		key := strings.ToLower(strings.TrimSpace(line[:eqIdx]))
		val := strings.TrimSpace(line[eqIdx+1:])

		switch section {
		case sectionInterface:
			switch key {
			case "privatekey":
				decoded, err := decodeKey32(val)
				if err != nil {
					return nil, fmt.Errorf("line %d: invalid PrivateKey: %w", lineNum+1, err)
				}
				cfg.PrivateKey = decoded
				sawPrivateKey = true
			case "address":
				for _, item := range splitCommaList(val) {
					prefix, err := parsePrefixOrAddr(item)
					if err != nil {
						return nil, fmt.Errorf("line %d: invalid Address %q: %w", lineNum+1, item, err)
					}
					cfg.Addresses = append(cfg.Addresses, prefix)
				}
			case "listenport":
				port, err := strconv.ParseUint(val, 10, 16)
				if err != nil {
					return nil, fmt.Errorf("line %d: invalid ListenPort %q", lineNum+1, val)
				}
				cfg.ListenPort = uint16(port)
			case "mtu":
				mtu, err := strconv.Atoi(val)
				if err != nil || mtu < minMTU || mtu > maxMTU {
					return nil, fmt.Errorf("line %d: invalid MTU %q", lineNum+1, val)
				}
				cfg.MTU = mtu
			case "dns":
				for _, item := range splitCommaList(val) {
					if addr, err := netip.ParseAddr(item); err == nil {
						cfg.DNSServers = append(cfg.DNSServers, addr.Unmap())
					} else if isValidDomainName(item) {
						cfg.DNSSearch = append(cfg.DNSSearch, item)
					} else {
						return nil, fmt.Errorf("line %d: invalid DNS entry %q", lineNum+1, item)
					}
				}
			case "preup", "postup", "predown", "postdown":
				cfg.Warnings = append(cfg.Warnings, fmt.Sprintf("ignored %s hook for security", key))
			case "table", "saveconfig", "fwmark":
				// Accepted wg-quick metadata keys, no-op on macOS userspace daemon.
			default:
				return nil, fmt.Errorf("line %d: unrecognized [Interface] key %q", lineNum+1, key)
			}

		case sectionPeer:
			switch key {
			case "publickey":
				decoded, err := decodeKey32(val)
				if err != nil {
					return nil, fmt.Errorf("line %d: invalid PublicKey: %w", lineNum+1, err)
				}
				currentPeer.PublicKey = decoded
			case "presharedkey":
				decoded, err := decodeKey32(val)
				if err != nil {
					return nil, fmt.Errorf("line %d: invalid PresharedKey: %w", lineNum+1, err)
				}
				currentPeer.PresharedKey = &decoded
			case "allowedips":
				for _, item := range splitCommaList(val) {
					prefix, err := parsePrefixOrAddr(item)
					if err != nil {
						return nil, fmt.Errorf("line %d: invalid AllowedIPs entry %q: %w", lineNum+1, item, err)
					}
					currentPeer.AllowedIPs = append(currentPeer.AllowedIPs, prefix.Masked())
				}
			case "endpoint":
				host, portStr, err := net.SplitHostPort(val)
				if err != nil {
					return nil, fmt.Errorf("line %d: invalid Endpoint %q: %w", lineNum+1, val, err)
				}
				port, err := strconv.ParseUint(portStr, 10, 16)
				if err != nil || port == 0 {
					return nil, fmt.Errorf("line %d: invalid Endpoint port %q", lineNum+1, portStr)
				}
				currentPeer.EndpointHost = host
				currentPeer.EndpointPort = uint16(port)
				currentPeer.HasEndpoint = true
			case "persistentkeepalive":
				if strings.EqualFold(val, "off") {
					currentPeer.PersistentKeepalive = 0
					continue
				}
				ka, err := strconv.ParseUint(val, 10, 16)
				if err != nil {
					return nil, fmt.Errorf("line %d: invalid PersistentKeepalive %q", lineNum+1, val)
				}
				currentPeer.PersistentKeepalive = uint16(ka)
			default:
				return nil, fmt.Errorf("line %d: unrecognized [Peer] key %q", lineNum+1, key)
			}

		default:
			return nil, fmt.Errorf("line %d: key %q outside of [Interface] or [Peer] section", lineNum+1, key)
		}
	}

	if err := flushPeer(); err != nil {
		return nil, err
	}
	if !sawInterface || !sawPrivateKey {
		return nil, errors.New("configuration is missing [Interface] PrivateKey")
	}

	return cfg, nil
}

// EffectiveMTU returns the configured MTU or the standard WireGuard default.
func (c *TunnelConfig) EffectiveMTU() int {
	if c.MTU >= minMTU {
		return c.MTU
	}
	return 1420
}

// BuildUAPI builds the wireguard-go IPC/UAPI configuration string.
// resolvedEndpoints maps peer index -> resolved AddrPort.
func (c *TunnelConfig) BuildUAPI(resolvedEndpoints map[int]netip.AddrPort) string {
	var b strings.Builder
	b.WriteString("private_key=")
	b.WriteString(hex.EncodeToString(c.PrivateKey[:]))
	b.WriteByte('\n')

	if c.ListenPort > 0 {
		fmt.Fprintf(&b, "listen_port=%d\n", c.ListenPort)
	}

	b.WriteString("replace_peers=true\n")

	for i, peer := range c.Peers {
		b.WriteString("public_key=")
		b.WriteString(hex.EncodeToString(peer.PublicKey[:]))
		b.WriteByte('\n')

		if peer.PresharedKey != nil {
			b.WriteString("preshared_key=")
			b.WriteString(hex.EncodeToString(peer.PresharedKey[:]))
			b.WriteByte('\n')
		}

		if ep, ok := resolvedEndpoints[i]; ok && ep.IsValid() {
			b.WriteString("endpoint=")
			b.WriteString(ep.String())
			b.WriteByte('\n')
		}

		if peer.PersistentKeepalive > 0 {
			fmt.Fprintf(&b, "persistent_keepalive_interval=%d\n", peer.PersistentKeepalive)
		}

		b.WriteString("replace_allowed_ips=true\n")
		for _, allowed := range peer.AllowedIPs {
			b.WriteString("allowed_ip=")
			b.WriteString(allowed.Masked().String())
			b.WriteByte('\n')
		}
	}

	return b.String()
}

func stripInlineComment(line string) string {
	if idx := strings.IndexByte(line, '#'); idx >= 0 {
		return line[:idx]
	}
	return line
}

func splitCommaList(val string) []string {
	parts := strings.Split(val, ",")
	out := make([]string, 0, len(parts))
	for _, p := range parts {
		if trimmed := strings.TrimSpace(p); trimmed != "" {
			out = append(out, trimmed)
		}
	}
	return out
}

func decodeKey32(b64 string) ([32]byte, error) {
	var out [32]byte
	raw, err := base64.StdEncoding.DecodeString(strings.TrimSpace(b64))
	if err != nil {
		return out, err
	}
	if len(raw) != 32 {
		return out, fmt.Errorf("expected 32 bytes, got %d", len(raw))
	}
	copy(out[:], raw)
	return out, nil
}

func parsePrefixOrAddr(s string) (netip.Prefix, error) {
	if strings.Contains(s, "/") {
		p, err := netip.ParsePrefix(s)
		if err != nil {
			return netip.Prefix{}, err
		}
		return netip.PrefixFrom(p.Addr().Unmap(), p.Bits()), nil
	}
	addr, err := netip.ParseAddr(s)
	if err != nil {
		return netip.Prefix{}, err
	}
	addr = addr.Unmap()
	return netip.PrefixFrom(addr, addr.BitLen()), nil
}

func isValidDomainName(s string) bool {
	if s == "" || len(s) > 253 {
		return false
	}
	for _, r := range s {
		if (r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z') ||
			(r >= '0' && r <= '9') || r == '-' || r == '.' || r == '_' {
			continue
		}
		return false
	}
	return true
}
