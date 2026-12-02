package outbound

import (
	"context"
	"errors"
	"net/netip"
	"slices"
	"strings"
	"time"
)

var (
	ErrTailscaleUnavailable = errors.New("Tailscale support is unavailable")
	ErrTailscaleStale       = errors.New("Tailscale session or authentication request is stale")
	ErrTailscalePeer        = errors.New("address is not a visible Tailscale peer")
)

type TailscaleDevice struct {
	ID             string       `json:"id"`
	Name           string       `json:"name"`
	HostName       string       `json:"hostName"`
	OS             string       `json:"os"`
	Addresses      []netip.Addr `json:"addresses"`
	Online         bool         `json:"online"`
	Active         bool         `json:"active"`
	ConnectionType string       `json:"connectionType"`
	Endpoint       string       `json:"endpoint"`
	Relay          string       `json:"relay"`
	PeerRelay      string       `json:"peerRelay"`
	ExitNode       bool         `json:"exitNode"`
	ExitNodeOption bool         `json:"exitNodeOption"`
}

type TailscaleStatus struct {
	Name           string            `json:"name"`
	State          string            `json:"state"`
	AuthURL        string            `json:"authUrl"`
	Tailnet        string            `json:"tailnet"`
	MagicDNSSuffix string            `json:"magicDnsSuffix"`
	Health         []string          `json:"health"`
	Self           *TailscaleDevice  `json:"self"`
	Peers          []TailscaleDevice `json:"peers"`
}

func NewTailscaleStatus(name, state string) TailscaleStatus {
	return TailscaleStatus{Name: name, State: state, Health: []string{}, Peers: []TailscaleDevice{}}
}

type TailscalePingAttempt struct {
	ConnectionType string   `json:"connectionType"`
	LatencyMs      *float64 `json:"latencyMs"`
	Endpoint       string   `json:"endpoint"`
	Relay          string   `json:"relay"`
	PeerRelay      string   `json:"peerRelay"`
	Error          string   `json:"error"`
}

type TailscalePingResult struct {
	TailscalePingAttempt
	IP        netip.Addr             `json:"ip"`
	Reachable bool                   `json:"reachable"`
	CheckedAt time.Time              `json:"checkedAt"`
	Attempts  []TailscalePingAttempt `json:"attempts"`
}

func (s TailscaleStatus) hasPeer(ip netip.Addr) bool {
	return slices.ContainsFunc(s.Peers, func(peer TailscaleDevice) bool {
		return slices.Contains(peer.Addresses, ip)
	})
}

func sortTailscalePeers(peers []TailscaleDevice) {
	slices.SortFunc(peers, func(a, b TailscaleDevice) int {
		if a.Online != b.Online {
			if a.Online {
				return -1
			}
			return 1
		}
		if order := strings.Compare(a.Name, b.Name); order != 0 {
			return order
		}
		return strings.Compare(a.ID, b.ID)
	})
}

type TailscaleManagement interface {
	Status(context.Context) (TailscaleStatus, error)
	Authenticate(context.Context, uint64, bool) error
	Ping(context.Context, netip.Addr) (TailscalePingResult, error)
}

var _ TailscaleManagement = (*Tailscale)(nil)
