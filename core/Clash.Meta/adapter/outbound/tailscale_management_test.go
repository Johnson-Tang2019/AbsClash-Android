//go:build with_gvisor && !no_tailscale

package outbound

import (
	"context"
	"errors"
	"net/netip"
	"testing"

	"github.com/metacubex/tailscale/ipn/ipnstate"
	"github.com/metacubex/tailscale/types/key"
)

func TestTailscalePassiveCallsLeaveSessionIdle(t *testing.T) {
	t.Setenv("SAFE_PATHS", t.TempDir())
	node, err := NewTailscale(TailscaleOption{Name: "test", StateDir: "absclash-tailnet-test"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = node.Close() })
	status, err := node.Status(context.Background())
	if err != nil || status.State != "Idle" || status.Peers == nil {
		t.Fatalf("expected idle status with a peers array, got %+v, %v", status, err)
	}
	if err := node.Authenticate(context.Background(), 2, false); err != nil {
		t.Fatal(err)
	}
	if err := node.Authenticate(context.Background(), 1, true); !errors.Is(err, ErrTailscaleStale) {
		t.Fatalf("out-of-order login: %v", err)
	}
	select {
	case <-node.session.started:
		t.Fatal("passive commands started the session")
	default:
	}
}

func TestTailscalePathEvidence(t *testing.T) {
	for _, tc := range []struct {
		name  string
		value ipnstate.PingResult
	}{
		{"unknown", ipnstate.PingResult{}},
		{"direct", ipnstate.PingResult{Endpoint: "192.0.2.10:41641"}},
		{"derp", ipnstate.PingResult{DERPRegionID: 1, Endpoint: "192.0.2.10:41641"}},
		{"peer-relay", ipnstate.PingResult{PeerRelay: "192.0.2.10:41641:vni:1", DERPRegionID: 1}},
		{"failed", ipnstate.PingResult{Err: "timeout"}},
	} {
		if got := classifyTailscalePing(&tc.value, nil); got.ConnectionType != tc.name {
			t.Errorf("%s classified as %s", tc.name, got.ConnectionType)
		}
	}
	v4 := netip.MustParseAddr("100.64.0.2")
	v6 := netip.MustParseAddr("fd7a:115c:a1e0::2")
	state := mapTailscaleStatus("test", &ipnstate.Status{Peer: map[key.NodePublic]*ipnstate.PeerStatus{
		key.NewNode().Public(): {ID: "visible", CurAddr: "192.0.2.1:1234", TailscaleIPs: []netip.Addr{v4, v6}},
		key.NewNode().Public(): {ID: "sharee", ShareeNode: true, TailscaleIPs: []netip.Addr{netip.MustParseAddr("100.64.0.3")}},
	}})
	if len(state.Peers) != 1 || !state.hasPeer(v4) || !state.hasPeer(v6) || state.Peers[0].ConnectionType != "idle" {
		t.Fatalf("wrong visible peers or path: %+v", state.Peers)
	}
}

func TestTailscaleReloadRetainsCompatibleSession(t *testing.T) {
	opts := TailscaleOption{Name: "test", StateDir: "absclash-tailnet-test"}
	old, err := NewTailscale(opts)
	if err != nil {
		t.Fatal(err)
	}
	defer old.Close()
	next, err := NewTailscale(opts)
	if err != nil {
		t.Fatal(err)
	}
	defer next.Close()
	next.adoptSession(old)
	if old.session != next.session || next.session.owners.Load() != 2 {
		t.Fatal("matching outbound did not retain its session")
	}
	if err := old.Close(); err != nil || next.session.ctx.Err() != nil {
		t.Fatalf("old outbound closed a still-retained session: %v", err)
	}
	if err := next.Close(); err != nil || next.session.ctx.Err() == nil {
		t.Fatalf("last owner did not close the session: %v", err)
	}
}
