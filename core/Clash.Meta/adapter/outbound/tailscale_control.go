//go:build with_gvisor && !no_tailscale

package outbound

import (
	"context"
	"errors"
	"net/netip"
	"strings"
	"time"

	"github.com/metacubex/tailscale/client/local"
	"github.com/metacubex/tailscale/ipn"
	"github.com/metacubex/tailscale/ipn/ipnstate"
	"github.com/metacubex/tailscale/tailcfg"
)

func (t *Tailscale) startedClient() (*local.Client, error) {
	if t.closed.Load() {
		return nil, ErrTailscaleStale
	}
	s := t.sessionForUse()
	select {
	case <-s.started:
		if s.startErr != nil {
			return nil, s.startErr
		}
		return s.server.LocalClient()
	default:
		return nil, nil
	}
}

func (t *Tailscale) Status(ctx context.Context) (TailscaleStatus, error) {
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	defer context.AfterFunc(t.sessionForUse().ctx, cancel)()
	lc, err := t.startedClient()
	if err != nil || lc == nil {
		return NewTailscaleStatus(t.Name(), "Idle"), err
	}
	status, err := lc.Status(ctx)
	if err != nil {
		return TailscaleStatus{}, err
	}
	return mapTailscaleStatus(t.Name(), status), nil
}

func mapTailscaleStatus(name string, source *ipnstate.Status) TailscaleStatus {
	result := NewTailscaleStatus(name, source.BackendState)
	result.AuthURL = source.AuthURL
	result.Health = append(result.Health, source.Health...)
	result.MagicDNSSuffix = source.MagicDNSSuffix
	if tailnet := source.CurrentTailnet; tailnet != nil {
		result.Tailnet = tailnet.Name
		result.MagicDNSSuffix = tailnet.MagicDNSSuffix
	}
	if source.Self != nil {
		self := mapTailscaleDevice(source.Self, source.TailscaleIPs)
		result.Self = &self
	}
	for _, peer := range source.Peer {
		if peer == nil || peer.ShareeNode {
			continue
		}
		result.Peers = append(result.Peers, mapTailscaleDevice(peer, peer.TailscaleIPs))
	}
	sortTailscalePeers(result.Peers)
	return result
}

func mapTailscaleDevice(peer *ipnstate.PeerStatus, addresses []netip.Addr) TailscaleDevice {
	id := string(peer.ID)
	if id == "" {
		id = peer.PublicKey.String()
	}
	name := strings.TrimSuffix(peer.DNSName, ".")
	if name == "" {
		name = peer.HostName
	}
	path := "unknown"
	switch {
	case !peer.Active:
		path = "idle"
	case peer.CurAddr != "":
		path = "direct"
	case peer.PeerRelay != "":
		path = "peer-relay"
	case peer.Relay != "":
		path = "derp"
	}
	return TailscaleDevice{
		ID: id, Name: name, HostName: peer.HostName, OS: peer.OS,
		Addresses: append([]netip.Addr{}, addresses...),
		Online:    peer.Online, Active: peer.Active,
		ConnectionType: path, Endpoint: peer.CurAddr, Relay: peer.Relay, PeerRelay: peer.PeerRelay,
		ExitNode: peer.ExitNode, ExitNodeOption: peer.ExitNodeOption,
	}
}

func (t *Tailscale) Authenticate(ctx context.Context, sequence uint64, login bool) error {
	if t.closed.Load() {
		return ErrTailscaleStale
	}
	s := t.sessionForUse()
	if sequence != 0 {
		for current := s.authIntent.Load(); ; current = s.authIntent.Load() {
			if sequence < current {
				return ErrTailscaleStale
			}
			if s.authIntent.CompareAndSwap(current, sequence) {
				break
			}
		}
	}
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	defer context.AfterFunc(s.ctx, cancel)()
	select {
	case s.authLock <- struct{}{}:
		defer func() { <-s.authLock }()
	case <-ctx.Done():
		return ctx.Err()
	}
	current := func() bool {
		return !t.closed.Load() && (sequence == 0 || s.authIntent.Load() == sequence)
	}
	if !current() {
		return ErrTailscaleStale
	}
	if login {
		if err := t.ensureStarted(ctx); err != nil {
			return err
		}
	}
	lc, err := t.startedClient()
	if err != nil || lc == nil {
		return err
	}
	if !current() {
		return ErrTailscaleStale
	}
	if !login {
		return lc.Logout(ctx)
	}
	status, err := lc.StatusWithoutPeers(ctx)
	if err != nil {
		return err
	}
	switch status.BackendState {
	case "Running", "Starting", "NeedsMachineAuth":
		return nil
	}
	if status.AuthURL != "" {
		return nil
	}
	if status.BackendState == "Stopped" {
		_, err = lc.EditPrefs(ctx, &ipn.MaskedPrefs{
			Prefs: ipn.Prefs{WantRunning: true}, WantRunningSet: true,
		})
		return err
	}
	prefs, err := lc.GetPrefs(ctx)
	if err != nil {
		return err
	}
	prefs.WantRunning = true
	if t.option.ControlURL != "" {
		prefs.ControlURL = t.option.ControlURL
	}
	if t.option.Hostname != "" {
		prefs.Hostname = t.option.Hostname
	}
	if t.option.AcceptRoutes != nil {
		prefs.RouteAll = *t.option.AcceptRoutes
	}
	if !current() {
		return ErrTailscaleStale
	}
	if err := lc.Start(ctx, ipn.Options{UpdatePrefs: prefs}); err != nil {
		return err
	}
	if !current() {
		return ErrTailscaleStale
	}
	return lc.StartLoginInteractive(ctx)
}

func (t *Tailscale) Ping(ctx context.Context, ip netip.Addr) (TailscalePingResult, error) {
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	defer context.AfterFunc(t.sessionForUse().ctx, cancel)()
	lc, err := t.startedClient()
	if err != nil {
		return TailscalePingResult{}, err
	}
	if lc == nil {
		return TailscalePingResult{}, errors.New("Tailscale is not running")
	}
	status, err := lc.Status(ctx)
	if err != nil {
		return TailscalePingResult{}, err
	}
	if status.BackendState != "Running" {
		return TailscalePingResult{}, errors.New("Tailscale is not running")
	}
	if !mapTailscaleStatus(t.Name(), status).hasPeer(ip) {
		return TailscalePingResult{}, ErrTailscalePeer
	}
	result := TailscalePingResult{IP: ip, Attempts: []TailscalePingAttempt{}}
	for i := 0; i < 6; i++ {
		if ctx.Err() != nil {
			break
		}
		attemptCtx, stop := context.WithTimeout(ctx, 1500*time.Millisecond)
		answer, err := lc.Ping(attemptCtx, ip, tailcfg.PingDisco)
		stop()
		attempt := classifyTailscalePing(answer, err)
		result.Attempts = append(result.Attempts, attempt)
		if !result.Reachable || attempt.ConnectionType != "failed" {
			result.TailscalePingAttempt = attempt
		}
		result.Reachable = result.Reachable || attempt.ConnectionType != "failed"
		if attempt.ConnectionType == "direct" || len(result.Attempts) == 6 {
			break
		}
		select {
		case <-time.After(400 * time.Millisecond):
		case <-ctx.Done():
		}
	}
	if len(result.Attempts) == 0 {
		return TailscalePingResult{}, ctx.Err()
	}
	result.CheckedAt = time.Now().UTC()
	return result, nil
}

func classifyTailscalePing(answer *ipnstate.PingResult, err error) TailscalePingAttempt {
	if err != nil {
		return TailscalePingAttempt{ConnectionType: "failed", Error: err.Error()}
	}
	if answer == nil {
		return TailscalePingAttempt{ConnectionType: "failed", Error: "No ping response"}
	}
	if answer.Err != "" {
		return TailscalePingAttempt{ConnectionType: "failed", Error: answer.Err}
	}
	path := "unknown"
	switch {
	case answer.PeerRelay != "":
		path = "peer-relay"
	case answer.DERPRegionID != 0:
		path = "derp"
	case answer.Endpoint != "":
		path = "direct"
	}
	latency := answer.LatencySeconds * 1000
	return TailscalePingAttempt{ConnectionType: path, LatencyMs: &latency,
		Relay: answer.DERPRegionCode, PeerRelay: answer.PeerRelay, Endpoint: answer.Endpoint}
}
