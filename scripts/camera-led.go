// Build inside the pinned go2rtc source module. URL arrives only via stdin.
package main

import (
	"fmt"
	"github.com/AlexxIT/go2rtc/pkg/hap"
	"io"
	"os"
	"slices"
	"strings"
)

func run() error {
	if len(os.Args) != 2 || !slices.Contains([]string{"get", "on", "off"}, os.Args[1]) {
		return fmt.Errorf("invalid operation")
	}
	b, e := io.ReadAll(io.LimitReader(os.Stdin, 16385))
	if e != nil || len(b) > 16384 {
		return fmt.Errorf("invalid input")
	}
	u := strings.TrimSpace(string(b))
	if !strings.HasPrefix(u, "homekit://") {
		return fmt.Errorf("invalid source")
	}
	c, e := hap.Dial(u)
	if e != nil {
		return fmt.Errorf("authentication failed")
	}
	defer c.Close()
	a, e := c.GetFirstAccessory()
	if e != nil {
		return fmt.Errorf("accessory unavailable")
	}
	var count int
	for _, s := range a.Services {
		for _, ch := range s.Characters {
			if ch.Type == "21D" {
				count++
			}
		}
	}
	if count != 1 {
		return fmt.Errorf("ambiguous monitoring light")
	}
	for _, s := range a.Services {
		for _, ch := range s.Characters {
			if ch.Type != "21D" {
				continue
			}
			if !slices.Contains(ch.Perms, "pr") {
				return fmt.Errorf("not readable")
			}
			if os.Args[1] != "get" {
				if !slices.Contains(ch.Perms, "pw") {
					return fmt.Errorf("not writable")
				}
				ch.Value = uint8(0)
				if os.Args[1] == "on" {
					ch.Value = uint8(1)
				}
				if c.PutCharacters(ch) != nil {
					return fmt.Errorf("write failed")
				}
			}
			if c.GetCharacter(ch) != nil {
				return fmt.Errorf("read failed")
			}
			v := fmt.Sprint(ch.Value)
			if v != "0" && v != "1" {
				return fmt.Errorf("unexpected state")
			}
			if (os.Args[1] == "on" && v != "1") || (os.Args[1] == "off" && v != "0") {
				return fmt.Errorf("write not verified")
			}
			fmt.Println(v)
			return nil
		}
	}
	return fmt.Errorf("not found")
}
func main() {
	if run() != nil {
		fmt.Fprintln(os.Stderr, "Monitoring light operation failed")
		os.Exit(1)
	}
}
