//go:build with_gvisor && !no_tailscale

package executor

import (
	"context"
	"errors"
	"testing"

	"github.com/metacubex/mihomo/adapter"
	"github.com/metacubex/mihomo/adapter/outbound"
	C "github.com/metacubex/mihomo/constant"
	P "github.com/metacubex/mihomo/constant/provider"
	"github.com/metacubex/mihomo/tunnel"
)

func parsedTailscale(t *testing.T) C.Proxy {
	t.Helper()
	proxy, err := adapter.ParseProxy(map[string]any{
		"type":      "tailscale",
		"name":      "tailnet",
		"state-dir": "tailnet-test",
	}, adapter.WithTunnelForAPI(tunnel.Tunnel))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = proxy.Close() })
	return proxy
}

func TestTailscaleReloadKeepsParsedSession(t *testing.T) {
	t.Cleanup(func() { updateProxies(nil, nil) })
	previous := parsedTailscale(t)
	updateProxies(map[string]C.Proxy{previous.Name(): previous}, nil)
	before := outbound.TailscaleOutbound(previous)
	if err := before.Authenticate(context.Background(), 2, false); err != nil {
		t.Fatal(err)
	}

	current := parsedTailscale(t)
	updateProxies(map[string]C.Proxy{current.Name(): current}, nil)
	after := outbound.TailscaleOutbound(current)
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if err := after.Authenticate(ctx, 1, true); !errors.Is(err, outbound.ErrTailscaleStale) {
		t.Fatalf("previous auth intent did not survive a parsed config reload: %v", err)
	}
}

type retainedProvider struct {
	P.ProxyProvider
	proxy C.Proxy
}

func (p retainedProvider) Proxies() []C.Proxy { return []C.Proxy{p.proxy} }
func (p retainedProvider) Version() uint32    { return 1 }

func TestTailscaleReloadRetainsProviderOutbound(t *testing.T) {
	t.Cleanup(func() { updateProxies(nil, nil) })
	proxy := parsedTailscale(t)
	providers := map[string]P.ProxyProvider{"fixture": retainedProvider{proxy: proxy}}
	updateProxies(nil, providers)
	updateProxies(nil, providers)
	target := outbound.TailscaleOutbound(proxy)
	if _, err := target.Status(context.Background()); err != nil {
		t.Fatalf("a retained provider outbound was closed: %v", err)
	}
	updateProxies(nil, nil)
	if _, err := target.Status(context.Background()); !errors.Is(err, outbound.ErrTailscaleStale) {
		t.Fatalf("a removed provider outbound was kept open: %v", err)
	}
}
