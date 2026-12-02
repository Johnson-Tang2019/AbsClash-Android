package core

import (
	"encoding/json"
	"testing"
)

func TestTailscaleRPCEmptyAndAbsent(t *testing.T) {
	for _, tc := range []struct {
		method   CoreMethod
		args     string
		response string
		code     string
	}{
		{tailscaleListMethod, "null", "[]", ""},
		{tailscaleStatusMethod, `{"name":"absclash-missing"}`, `{"name":"absclash-missing","state":"Absent","authUrl":"","tailnet":"","magicDnsSuffix":"","health":[],"self":null,"peers":[]}`, ""},
		{tailscaleLoginMethod, `{"name":"absclash-missing"}`, "", "tailscale_absent"},
		{tailscaleLogoutMethod, `{"name":"  "}`, "", "invalid_arguments"},
		{tailscalePingMethod, `{}`, "", "invalid_arguments"},
	} {
		data := handleMethodCall(&MethodCall{Method: tc.method, Arguments: json.RawMessage(tc.args)})
		var response struct {
			Result json.RawMessage
			Error  *MethodError
		}
		if err := json.Unmarshal(data, &response); err != nil {
			t.Fatal(err)
		}
		if tc.code != "" {
			if response.Error == nil || response.Error.Code != tc.code {
				t.Errorf("%s: %s", tc.method, data)
			}
		} else if response.Error != nil || string(response.Result) != tc.response {
			t.Errorf("%s: %s", tc.method, data)
		}
	}
}
