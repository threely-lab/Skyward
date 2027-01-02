//go:build windows

package core

import (
	"fmt"
	"net"
	"strings"

	"github.com/Microsoft/go-winio"
)

func dial(path string) (net.Conn, error) {
	if !strings.HasPrefix(path, `\\.\pipe\SkywardCore_`) {
		return nil, fmt.Errorf("invalid pipe path")
	}
	return winio.DialPipe(path, nil)
}
