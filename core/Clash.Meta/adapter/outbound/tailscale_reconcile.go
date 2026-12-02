package outbound

import C "github.com/metacubex/mihomo/constant"

func TailscaleOutbound(proxy C.Proxy) *Tailscale {
	if proxy == nil {
		return nil
	}
	adapter := proxy.Adapter()
	if wrapped, ok := adapter.(*autoCloseProxyAdapter); ok {
		adapter = wrapped.ProxyAdapter
	}
	target, _ := adapter.(*Tailscale)
	return target
}

func ReconcileTailscale(old, next map[string]C.Proxy) {
	retained := make(map[C.Proxy]bool)
	for name, proxy := range next {
		retained[proxy] = true
		previous := old[name]
		if previous == proxy {
			continue
		}
		from, to := TailscaleOutbound(previous), TailscaleOutbound(proxy)
		if from != nil && to != nil {
			to.adoptSession(from)
		}
	}
	for _, proxy := range old {
		if !retained[proxy] && TailscaleOutbound(proxy) != nil {
			_ = proxy.Close()
		}
	}
}
