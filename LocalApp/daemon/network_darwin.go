//go:build darwin

package main

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"net/netip"
	"os/exec"
	"regexp"
	"sort"
	"strings"
	"time"
)

const cmdTimeout = 10 * time.Second

type defaultRouteInfo struct {
	Gateway   string
	Interface string
}

type appliedRoute struct {
	args []string // arguments for `route -n delete ...`
}

// RouteState tracks all routes added by the daemon so teardown removes them cleanly.
type RouteState struct {
	routes []appliedRoute
}

func (r *RouteState) Restore(logger *RingLogger) {
	if r == nil {
		return
	}
	for i := len(r.routes) - 1; i >= 0; i-- {
		args := append([]string{"-n", "delete"}, r.routes[i].args...)
		if out, err := runCmd("/sbin/route", args...); err != nil {
			logger.Debugf("route cleanup (%s): %v (%s)", strings.Join(args, " "), err, strings.TrimSpace(out))
		}
	}
}

// DNSServiceBackup holds original scutil DNS state for a single macOS network service.
type DNSServiceBackup struct {
	ServiceID   string
	HadKey      bool
	Servers     []string
	Search      []string
	MatchDomain []string
}

// DNSState tracks original DNS configurations across modified macOS network services.
type DNSState struct {
	backups []DNSServiceBackup
}

func ConfigureInterface(ifName string, cfg *TunnelConfig, logger *RingLogger) error {
	if len(cfg.Addresses) == 0 {
		return errors.New("tunnel configuration has no Interface Address entries")
	}

	v4Count := 0
	v6Count := 0
	for _, prefix := range cfg.Addresses {
		addr := prefix.Addr().Unmap()
		if addr.Is4() {
			mask := ipv4Netmask(prefix.Bits())
			args := []string{ifName, "inet", addr.String(), addr.String(), "netmask", mask}
			if v4Count > 0 {
				args = append(args, "alias")
			} else {
				args = append(args, "up")
			}
			if out, err := runCmd("/sbin/ifconfig", args...); err != nil {
				return fmt.Errorf("ifconfig %s failed: %w (%s)", strings.Join(args, " "), err, strings.TrimSpace(out))
			}
			v4Count++
		} else {
			args := []string{ifName, "inet6", fmt.Sprintf("%s/%d", addr.String(), prefix.Bits())}
			if v6Count > 0 {
				args = append(args, "alias")
			} else {
				args = append(args, "up")
			}
			if out, err := runCmd("/sbin/ifconfig", args...); err != nil {
				return fmt.Errorf("ifconfig %s failed: %w (%s)", strings.Join(args, " "), err, strings.TrimSpace(out))
			}
			v6Count++
		}
	}

	mtu := cfg.EffectiveMTU()
	if out, err := runCmd("/sbin/ifconfig", ifName, "mtu", fmt.Sprintf("%d", mtu), "up"); err != nil {
		return fmt.Errorf("ifconfig mtu %d failed: %w (%s)", mtu, err, strings.TrimSpace(out))
	}

	logger.Infof("Configured interface %s (MTU %d, %d IPv4, %d IPv6)", ifName, mtu, v4Count, v6Count)
	return nil
}

func ApplyRoutes(ifName string, cfg *TunnelConfig, endpointIPs []netip.Addr, logger *RingLogger) (*RouteState, error) {
	state := &RouteState{}
	v4Default := getDefaultRoute(false)
	v6Default := getDefaultRoute(true)

	hasV4DefaultAllowed := false
	hasV6DefaultAllowed := false
	for _, peer := range cfg.Peers {
		for _, allowed := range peer.AllowedIPs {
			m := allowed.Masked()
			if m.Addr().Is4() && m.Bits() == 0 {
				hasV4DefaultAllowed = true
			}
			if m.Addr().Is6() && m.Bits() == 0 {
				hasV6DefaultAllowed = true
			}
		}
	}

	addRoute := func(args []string) error {
		full := append([]string{"-n", "add"}, args...)
		out, err := runCmd("/sbin/route", full...)
		if err != nil {
			// If route already exists, replace it so our tunnel takes precedence.
			if strings.Contains(out, "File exists") {
				chg := append([]string{"-n", "change"}, args...)
				if out2, err2 := runCmd("/sbin/route", chg...); err2 != nil {
					return fmt.Errorf("route %s failed: %w (%s)", strings.Join(chg, " "), err2, strings.TrimSpace(out2))
				}
				state.routes = append(state.routes, appliedRoute{args: args})
				return nil
			}
			return fmt.Errorf("route %s failed: %w (%s)", strings.Join(full, " "), err, strings.TrimSpace(out))
		}
		state.routes = append(state.routes, appliedRoute{args: args})
		return nil
	}

	// 1. Add host bypass routes for peer endpoints when routing default traffic (or covering endpoint) through the tunnel.
	seenEndpoint := make(map[netip.Addr]struct{})
	for _, epIP := range endpointIPs {
		epIP = epIP.Unmap()
		if !epIP.IsValid() || epIP.IsLoopback() {
			continue
		}
		if _, dup := seenEndpoint[epIP]; dup {
			continue
		}
		seenEndpoint[epIP] = struct{}{}

		needsBypass := (epIP.Is4() && hasV4DefaultAllowed) || (epIP.Is6() && hasV6DefaultAllowed) || endpointCoveredByAllowedIPs(epIP, cfg.Peers)
		if !needsBypass {
			continue
		}

		if epIP.Is4() && v4Default != nil {
			var args []string
			if v4Default.Gateway != "" {
				args = []string{"-inet", "-host", epIP.String(), v4Default.Gateway}
			} else if v4Default.Interface != "" {
				args = []string{"-inet", "-host", epIP.String(), "-interface", v4Default.Interface}
			}
			if len(args) > 0 {
				if err := addRoute(args); err != nil {
					state.Restore(logger)
					return nil, err
				}
				logger.Debugf("Added endpoint bypass route for %s via %s%s", epIP, v4Default.Gateway, v4Default.Interface)
			}
		} else if epIP.Is6() && v6Default != nil {
			var args []string
			if v6Default.Gateway != "" {
				args = []string{"-inet6", "-host", epIP.String(), v6Default.Gateway}
			} else if v6Default.Interface != "" {
				args = []string{"-inet6", "-host", epIP.String(), "-interface", v6Default.Interface}
			}
			if len(args) > 0 {
				if err := addRoute(args); err != nil {
					state.Restore(logger)
					return nil, err
				}
				logger.Debugf("Added IPv6 endpoint bypass route for %s", epIP)
			}
		}
	}

	// 2. Add interface subnet routes.
	seenPrefixes := make(map[netip.Prefix]struct{})
	for _, addrPrefix := range cfg.Addresses {
		masked := addrPrefix.Masked()
		if _, dup := seenPrefixes[masked]; dup {
			continue
		}
		seenPrefixes[masked] = struct{}{}
		if err := addInterfacePrefixRoute(addRoute, masked, ifName); err != nil {
			state.Restore(logger)
			return nil, err
		}
	}

	// 3. Add AllowedIPs routes (splitting 0.0.0.0/0 and ::/0 into half-spaces like wg-quick).
	for _, peer := range cfg.Peers {
		for _, allowed := range peer.AllowedIPs {
			masked := allowed.Masked()
			if masked.Addr().Is4() && masked.Bits() == 0 {
				for _, half := range []string{"0.0.0.0/1", "128.0.0.0/1"} {
					p := netip.MustParsePrefix(half)
					if _, dup := seenPrefixes[p]; dup {
						continue
					}
					seenPrefixes[p] = struct{}{}
					if err := addRoute([]string{"-inet", "-net", half, "-interface", ifName}); err != nil {
						state.Restore(logger)
						return nil, err
					}
				}
				continue
			}
			if masked.Addr().Is6() && masked.Bits() == 0 {
				for _, half := range []string{"::/1", "8000::/1"} {
					p := netip.MustParsePrefix(half)
					if _, dup := seenPrefixes[p]; dup {
						continue
					}
					seenPrefixes[p] = struct{}{}
					if err := addRoute([]string{"-inet6", "-net", half, "-interface", ifName}); err != nil {
						state.Restore(logger)
						return nil, err
					}
				}
				continue
			}

			if _, dup := seenPrefixes[masked]; dup {
				continue
			}
			seenPrefixes[masked] = struct{}{}
			if err := addInterfacePrefixRoute(addRoute, masked, ifName); err != nil {
				state.Restore(logger)
				return nil, err
			}
		}
	}

	logger.Infof("Installed %d route(s) for %s", len(state.routes), ifName)
	return state, nil
}

func addInterfacePrefixRoute(addRoute func([]string) error, prefix netip.Prefix, ifName string) error {
	if prefix.Addr().Is4() {
		return addRoute([]string{"-inet", "-net", prefix.String(), "-interface", ifName})
	}
	return addRoute([]string{"-inet6", "-net", prefix.String(), "-interface", ifName})
}

func endpointCoveredByAllowedIPs(ep netip.Addr, peers []PeerConfig) bool {
	for _, peer := range peers {
		for _, allowed := range peer.AllowedIPs {
			if allowed.Contains(ep) {
				return true
			}
		}
	}
	return false
}

func getDefaultRoute(ipv6 bool) *defaultRouteInfo {
	args := []string{"-n", "get"}
	if ipv6 {
		args = append(args, "-inet6")
	}
	args = append(args, "default")
	out, err := runCmd("/sbin/route", args...)
	if err != nil {
		return nil
	}
	info := &defaultRouteInfo{}
	for _, line := range strings.Split(out, "\n") {
		line = strings.TrimSpace(line)
		if strings.HasPrefix(line, "gateway:") {
			gw := strings.TrimSpace(strings.TrimPrefix(line, "gateway:"))
			if !strings.HasPrefix(gw, "link#") {
				info.Gateway = gw
			}
		} else if strings.HasPrefix(line, "interface:") {
			info.Interface = strings.TrimSpace(strings.TrimPrefix(line, "interface:"))
		}
	}
	if info.Gateway == "" && info.Interface == "" {
		return nil
	}
	return info
}

func ipv4Netmask(bits int) string {
	if bits < 0 {
		bits = 0
	}
	if bits > 32 {
		bits = 32
	}
	var mask uint32
	if bits > 0 {
		mask = ^uint32(0) << uint(32-bits)
	}
	return fmt.Sprintf("%d.%d.%d.%d", byte(mask>>24), byte(mask>>16), byte(mask>>8), byte(mask))
}

// ApplyDNS configures macOS dynamic store DNS for active primary network services
// and returns a DNSState capable of restoring the previous configuration.
func ApplyDNS(cfg *TunnelConfig, logger *RingLogger) (*DNSState, error) {
	if len(cfg.DNSServers) == 0 && len(cfg.DNSSearch) == 0 {
		return &DNSState{}, nil
	}

	serviceIDs := discoverActiveDNSServices()
	if len(serviceIDs) == 0 {
		logger.Infof("No active macOS network services found for DNS override; skipping DNS setup")
		return &DNSState{}, nil
	}

	servers := make([]string, 0, len(cfg.DNSServers))
	for _, addr := range cfg.DNSServers {
		servers = append(servers, addr.String())
	}

	hasDefaultRoute := false
	for _, peer := range cfg.Peers {
		for _, allowed := range peer.AllowedIPs {
			if allowed.Bits() == 0 {
				hasDefaultRoute = true
				break
			}
		}
	}

	state := &DNSState{}
	var script strings.Builder
	for _, svcID := range serviceIDs {
		backup := readServiceDNSBackup(svcID)
		state.backups = append(state.backups, backup)

		fmt.Fprintf(&script, "d.init\n")
		if len(servers) > 0 {
			fmt.Fprintf(&script, "d.add ServerAddresses * %s\n", strings.Join(servers, " "))
		}
		if len(cfg.DNSSearch) > 0 {
			fmt.Fprintf(&script, "d.add SearchDomains * %s\n", strings.Join(cfg.DNSSearch, " "))
		}
		if hasDefaultRoute {
			// Match all queries when routing all traffic through the VPN.
			fmt.Fprintf(&script, "d.add SupplementalMatchDomains * \"\"\n")
		} else if len(cfg.DNSSearch) > 0 {
			fmt.Fprintf(&script, "d.add SupplementalMatchDomains * %s\n", strings.Join(cfg.DNSSearch, " "))
		}
		fmt.Fprintf(&script, "set State:/Network/Service/%s/DNS\n", svcID)
	}

	if out, err := runScutil(script.String()); err != nil {
		state.Restore(logger)
		return nil, fmt.Errorf("scutil DNS apply failed: %w (%s)", err, strings.TrimSpace(out))
	}

	_, _ = runCmd("/usr/bin/dscacheutil", "-flushcache")
	logger.Infof("Applied DNS (%s) on %d macOS service(s)", strings.Join(servers, ", "), len(serviceIDs))
	return state, nil
}

func (d *DNSState) Restore(logger *RingLogger) {
	if d == nil || len(d.backups) == 0 {
		return
	}
	var script strings.Builder
	for _, backup := range d.backups {
		key := fmt.Sprintf("State:/Network/Service/%s/DNS", backup.ServiceID)
		if !backup.HadKey {
			fmt.Fprintf(&script, "remove %s\n", key)
			continue
		}
		fmt.Fprintf(&script, "d.init\n")
		if len(backup.Servers) > 0 {
			fmt.Fprintf(&script, "d.add ServerAddresses * %s\n", strings.Join(backup.Servers, " "))
		}
		if len(backup.Search) > 0 {
			fmt.Fprintf(&script, "d.add SearchDomains * %s\n", strings.Join(backup.Search, " "))
		}
		if len(backup.MatchDomain) > 0 {
			fmt.Fprintf(&script, "d.add SupplementalMatchDomains * %s\n", strings.Join(backup.MatchDomain, " "))
		}
		fmt.Fprintf(&script, "set %s\n", key)
	}
	if out, err := runScutil(script.String()); err != nil {
		logger.Errorf("scutil DNS restore warning: %v (%s)", err, strings.TrimSpace(out))
	} else {
		_, _ = runCmd("/usr/bin/dscacheutil", "-flushcache")
		logger.Infof("Restored original DNS configuration on %d macOS service(s)", len(d.backups))
	}
}

var (
	primaryServiceRe = regexp.MustCompile(`PrimaryService\s*:\s*([A-Fa-f0-9-]+)`)
	serviceDNSKeyRe  = regexp.MustCompile(`State:/Network/Service/([^/]+)/DNS`)
	scutilArrayItem  = regexp.MustCompile(`^\s*\d+\s*:\s*(.+)$`)
)

func discoverActiveDNSServices() []string {
	seen := make(map[string]struct{})
	for _, globalKey := range []string{"State:/Network/Global/IPv4", "State:/Network/Global/IPv6"} {
		out, err := runScutil("show " + globalKey + "\n")
		if err == nil {
			if m := primaryServiceRe.FindStringSubmatch(out); len(m) == 2 {
				seen[m[1]] = struct{}{}
			}
		}
	}
	out, err := runScutil("list State:/Network/Service/[^/]+/DNS\n")
	if err == nil {
		for _, m := range serviceDNSKeyRe.FindAllStringSubmatch(out, -1) {
			if len(m) == 2 {
				seen[m[1]] = struct{}{}
			}
		}
	}

	ids := make([]string, 0, len(seen))
	for id := range seen {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	return ids
}

func readServiceDNSBackup(serviceID string) DNSServiceBackup {
	backup := DNSServiceBackup{ServiceID: serviceID}
	out, err := runScutil(fmt.Sprintf("show State:/Network/Service/%s/DNS\n", serviceID))
	if err != nil || strings.Contains(out, "No such key") {
		return backup
	}
	backup.HadKey = true

	var currentArray string
	for _, line := range strings.Split(out, "\n") {
		trimmed := strings.TrimSpace(line)
		switch {
		case strings.HasPrefix(trimmed, "ServerAddresses"):
			currentArray = "servers"
		case strings.HasPrefix(trimmed, "SearchDomains"):
			currentArray = "search"
		case strings.HasPrefix(trimmed, "SupplementalMatchDomains"):
			currentArray = "match"
		case trimmed == "}":
			currentArray = ""
		default:
			if currentArray != "" {
				if m := scutilArrayItem.FindStringSubmatch(line); len(m) == 2 {
					val := strings.TrimSpace(m[1])
					if val == "" {
						val = `""`
					}
					switch currentArray {
					case "servers":
						backup.Servers = append(backup.Servers, val)
					case "search":
						backup.Search = append(backup.Search, val)
					case "match":
						backup.MatchDomain = append(backup.MatchDomain, val)
					}
				}
			}
		}
	}
	return backup
}

func runScutil(stdinScript string) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), cmdTimeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, "/usr/sbin/scutil")
	cmd.Stdin = strings.NewReader(stdinScript)
	var out bytes.Buffer
	cmd.Stdout = &out
	cmd.Stderr = &out
	err := cmd.Run()
	return out.String(), err
}

func runCmd(bin string, args ...string) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), cmdTimeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, bin, args...)
	var out bytes.Buffer
	cmd.Stdout = &out
	cmd.Stderr = &out
	err := cmd.Run()
	return out.String(), err
}
