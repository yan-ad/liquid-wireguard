package main

import (
	"encoding/base64"
	"net/netip"
	"strings"
	"testing"
)

func testKey(seed byte) string {
	var b [32]byte
	for i := range b {
		b[i] = seed + byte(i)
	}
	return base64.StdEncoding.EncodeToString(b[:])
}

func TestParseWgQuickConfig(t *testing.T) {
	priv := testKey(1)
	pub := testKey(40)
	psk := testKey(90)

	raw := `
# Sample config
[Interface]
PrivateKey = ` + priv + `
Address = 10.66.66.2/32, fd42:42:42::2/128
DNS = 1.1.1.1, 2606:4700:4700::1111, corp.internal
MTU = 1380
ListenPort = 51820
PostUp = echo should-be-ignored

[Peer]
PublicKey = ` + pub + `
PresharedKey = ` + psk + `
Endpoint = vpn.example.com:51820
AllowedIPs = 0.0.0.0/0, ::/0
PersistentKeepalive = 25
`

	cfg, err := ParseWgQuickConfig("office", raw)
	if err != nil {
		t.Fatalf("ParseWgQuickConfig failed: %v", err)
	}
	if cfg.Name != "office" {
		t.Fatalf("unexpected name: %q", cfg.Name)
	}
	if cfg.MTU != 1380 || cfg.EffectiveMTU() != 1380 {
		t.Fatalf("unexpected MTU: %d", cfg.MTU)
	}
	if cfg.ListenPort != 51820 {
		t.Fatalf("unexpected ListenPort: %d", cfg.ListenPort)
	}
	if len(cfg.Addresses) != 2 {
		t.Fatalf("expected 2 addresses, got %d", len(cfg.Addresses))
	}
	if len(cfg.DNSServers) != 2 || len(cfg.DNSSearch) != 1 || cfg.DNSSearch[0] != "corp.internal" {
		t.Fatalf("unexpected DNS parse: servers=%v search=%v", cfg.DNSServers, cfg.DNSSearch)
	}
	if len(cfg.Warnings) != 1 {
		t.Fatalf("expected 1 warning for PostUp, got %v", cfg.Warnings)
	}
	if len(cfg.Peers) != 1 {
		t.Fatalf("expected 1 peer, got %d", len(cfg.Peers))
	}
	peer := cfg.Peers[0]
	if peer.EndpointHost != "vpn.example.com" || peer.EndpointPort != 51820 || !peer.HasEndpoint {
		t.Fatalf("unexpected endpoint: %+v", peer)
	}
	if peer.PresharedKey == nil {
		t.Fatalf("expected PresharedKey to be set")
	}
	if peer.PersistentKeepalive != 25 {
		t.Fatalf("expected keepalive 25, got %d", peer.PersistentKeepalive)
	}

	uapi := cfg.BuildUAPI(map[int]netip.AddrPort{
		0: netip.MustParseAddrPort("203.0.113.10:51820"),
	})
	for _, want := range []string{
		"private_key=",
		"listen_port=51820",
		"replace_peers=true",
		"public_key=",
		"preshared_key=",
		"endpoint=203.0.113.10:51820",
		"persistent_keepalive_interval=25",
		"allowed_ip=0.0.0.0/0",
		"allowed_ip=::/0",
	} {
		if !strings.Contains(uapi, want) {
			t.Fatalf("expected UAPI to contain %q, got:\n%s", want, uapi)
		}
	}
}

func TestParseWgQuickConfigRejectsMissingKey(t *testing.T) {
	_, err := ParseWgQuickConfig("bad", "[Interface]\nAddress = 10.0.0.2/32\n")
	if err == nil {
		t.Fatal("expected error for missing PrivateKey")
	}
}

func TestIPv4Netmask(t *testing.T) {
	cases := map[int]string{
		0:  "0.0.0.0",
		8:  "255.0.0.0",
		24: "255.255.255.0",
		32: "255.255.255.255",
	}
	for bits, want := range cases {
		if got := ipv4Netmask(bits); got != want {
			t.Fatalf("ipv4Netmask(%d) = %q, want %q", bits, got, want)
		}
	}
}

func TestRingLoggerSince(t *testing.T) {
	l := NewRingLogger()
	l.Infof("first")
	l.Errorf("second")
	all := l.Since(0)
	if len(all) != 2 {
		t.Fatalf("expected 2 entries, got %d", len(all))
	}
	sinceFirst := l.Since(all[0].Seq)
	if len(sinceFirst) != 1 || sinceFirst[0].Message != "second" {
		t.Fatalf("unexpected entries since first: %+v", sinceFirst)
	}
}
