// container-init launches the browser controller or one of the preserved
// direct media modes. The selected process receives Docker signals.
package main

import (
	"fmt"
	"os"
	"os/exec"
	"syscall"
)

const (
	appPath        = "/opt/netatmo-welcome-local/netatmo-local"
	mediaPath      = "/opt/netatmo-welcome-local/go2rtc"
	defaultDataDir = "/var/lib/netatmo-welcome-local"
)

func fail(format string, args ...any) {
	fmt.Fprintf(os.Stderr, format+"\n", args...)
	os.Exit(1)
}

func main() {
	mode := "main"
	if len(os.Args) > 1 {
		mode = os.Args[1]
	}
	dataDir := os.Getenv("NETATMO_DATA_DIR")
	if dataDir == "" {
		dataDir = defaultDataDir
	}
	config := dataDir + "/go2rtc.yaml"
	if mode == "apple" {
		config = dataDir + "/apple.yaml"
	} else if mode == "gui" {
		if err := syscall.Exec(appPath, []string{appPath, "--data-dir", dataDir, "gui", "--native", "--no-browser"}, os.Environ()); err != nil {
			fail("cannot start browser controller")
		}
	} else if mode != "main" {
		fail("unsupported container mode")
	}
	if mode == "main" {
		init := exec.Command(appPath, "--data-dir", dataDir, "init")
		init.Stdout = os.Stdout
		init.Stderr = os.Stderr
		if err := init.Run(); err != nil {
			fail("configuration initialization failed")
		}
	} else if _, err := os.Stat(config); err != nil {
		fail("Apple configuration is missing")
	}
	if err := syscall.Exec(mediaPath, []string{mediaPath, "-config", config}, os.Environ()); err != nil {
		fail("cannot start media server")
	}
}
