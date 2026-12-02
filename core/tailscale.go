package core

import (
	"context"
	"errors"
	"net/netip"
	"runtime"
	"slices"
	"strings"
	"time"

	"github.com/metacubex/mihomo/adapter/outbound"
	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel"
)

type tailscaleArguments struct {
	Name string `json:"name"`
	IP   string `json:"ip"`
}

type tailscaleNetwork struct {
	Name string `json:"name"`
}

func listTailscale() []tailscaleNetwork {
	networks := []tailscaleNetwork{}
	for name, proxy := range tunnel.AllProxies() {
		if outbound.TailscaleOutbound(proxy) != nil {
			networks = append(networks, tailscaleNetwork{Name: name})
		}
	}
	slices.SortFunc(networks, func(a, b tailscaleNetwork) int {
		return strings.Compare(a.Name, b.Name)
	})
	return networks
}

func invalidTailscale(message string) *MethodError {
	return &MethodError{Code: "invalid_arguments", Message: message}
}

func withTailscale(timeout time.Duration, run func(context.Context, *MethodCall, tailscaleArguments, outbound.TailscaleManagement) (any, error)) methodHandler {
	return func(call *MethodCall) (any, error) {
		args, err := decodeArguments[tailscaleArguments](call)
		if err != nil {
			return nil, err
		}
		if strings.TrimSpace(args.Name) == "" {
			return nil, invalidTailscale("Tailscale outbound name is required")
		}
		proxy := tunnel.AllProxies()[args.Name]
		if proxy == nil {
			if call.Method == tailscaleStatusMethod {
				return outbound.NewTailscaleStatus(args.Name, "Absent"), nil
			}
			return nil, &MethodError{Code: "tailscale_absent", Message: "Tailscale outbound does not exist"}
		}
		if proxy.Type() != C.Tailscale {
			return nil, invalidTailscale("The selected outbound is not Tailscale")
		}
		target := outbound.TailscaleOutbound(proxy)
		if target == nil {
			return nil, outbound.ErrTailscaleUnavailable
		}
		defer runtime.KeepAlive(proxy)
		ctx, cancel := context.WithTimeout(context.Background(), timeout)
		defer cancel()
		result, err := run(ctx, call, args, target)
		if errors.Is(err, outbound.ErrTailscaleStale) || tunnel.AllProxies()[args.Name] != proxy {
			return nil, &MethodError{Code: "stale_tailscale_session", Message: outbound.ErrTailscaleStale.Error()}
		}
		if errors.Is(err, outbound.ErrTailscalePeer) {
			return nil, invalidTailscale(err.Error())
		}
		return result, err
	}
}

func tailscaleAuth(login bool, timeout time.Duration) methodHandler {
	return withTailscale(timeout, func(ctx context.Context, call *MethodCall, _ tailscaleArguments, target outbound.TailscaleManagement) (any, error) {
		return nil, target.Authenticate(ctx, call.seq, login)
	})
}

func handleTailscaleStatus(ctx context.Context, _ *MethodCall, _ tailscaleArguments, target outbound.TailscaleManagement) (any, error) {
	return target.Status(ctx)
}

func handleTailscalePing(ctx context.Context, _ *MethodCall, args tailscaleArguments, target outbound.TailscaleManagement) (any, error) {
	ip, err := netip.ParseAddr(args.IP)
	if err != nil || ip.Zone() != "" {
		return nil, invalidTailscale("A literal Tailscale peer address without a zone is required")
	}
	return target.Ping(ctx, ip)
}
