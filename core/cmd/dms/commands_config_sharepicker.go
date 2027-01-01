package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"

	"github.com/BurntSushi/toml"
	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/umbrielconf"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
	"github.com/spf13/cobra"
)

const (
	umbrielPortalBus    = "org.freedesktop.impl.portal.desktop.umbriel"
	umbrielPortalConfig = "xdg-desktop-portal-umbriel/config.toml"
	// Keeps the user's own chooser line in the file so disabling can put it back.
	replacedChooserPrefix = "# Replaced by DMS: "
	// Keeps a hand-customised DMS picker line while the picker is off.
	disabledChooserPrefix = "# Disabled by DMS: "
)

const shellWordPart = `'[^']*'|"[^"$\x60\\]*"|\\.|[^\s'"\\$\x60~;&|()<>]`

var (
	shellWordPartRe = regexp.MustCompile(shellWordPart)
	dmsPickerRe     = regexp.MustCompile(`^\s*((?:` + shellWordPart + `)+)\s+portal-screencast(\s.*)?$`)
)

type sharePickerStatus struct {
	Available bool `json:"available"`
	Enabled   bool `json:"enabled"`
	// Relative to the XDG config dir, for messages.
	Config string `json:"config"`
}

var sharePickerCmd = &cobra.Command{
	Use:   "share-picker <compositor> [enable|disable]",
	Short: "Show or change whether the compositor's portal uses the DMS share picker",
	Long:  "Turn the DMS screen share picker on or off in the config of the compositor's portal. Prints the resulting status as JSON; without an action nothing is changed.",
	Args:  cobra.RangeArgs(1, 2),
	ValidArgsFunction: func(cmd *cobra.Command, args []string, toComplete string) ([]string, cobra.ShellCompDirective) {
		switch len(args) {
		case 0:
			return []string{"umbriel"}, cobra.ShellCompDirectiveNoFileComp
		case 1:
			return []string{"enable", "disable"}, cobra.ShellCompDirectiveNoFileComp
		}
		return nil, cobra.ShellCompDirectiveNoFileComp
	},
	Run: func(cmd *cobra.Command, args []string) {
		if strings.ToLower(args[0]) != "umbriel" {
			log.Fatalf("Unsupported compositor: %s", args[0])
		}
		path := filepath.Join(utils.XDGConfigHome(), umbrielPortalConfig)
		if len(args) == 2 {
			command := ""
			switch args[1] {
			case "enable":
				command = sharePickerCommand()
			case "disable":
			default:
				log.Fatalf("Unknown action: %s", args[1])
			}
			if err := updateSharePicker(path, command); err != nil {
				log.Fatalf("Error updating %s: %v", path, err)
			}
		}

		content, err := readOptional(path)
		if err != nil {
			log.Fatalf("Error reading %s: %v", path, err)
		}
		chooser, err := configuredChooser(content)
		if err != nil {
			log.Fatalf("Error parsing %s: %v", path, err)
		}
		status := sharePickerStatus{
			Available: utils.IsSessionDBusServiceActivatable(umbrielPortalBus),
			Enabled:   isDMSSharePicker(chooser) && sharePickerResolves(chooser),
			Config:    umbrielPortalConfig,
		}
		output, _ := json.Marshal(status)
		fmt.Println(string(output))
	},
}

func init() {
	configCmd.AddCommand(sharePickerCmd)
}

func sharePickerCommand() string {
	path, err := os.Executable()
	// os.Executable resolves symlinks, so it can name a versioned directory that an update removes.
	if found, lookErr := exec.LookPath("dms"); lookErr == nil {
		if err != nil || strings.HasPrefix(path, "/nix/store/") || sameFile(path, found) {
			path = found
		}
	}
	if path == "" {
		path = "dms"
	}
	return shellQuote(path) + " " + portalScreencastCmd.Name()
}

func sameFile(a, b string) bool {
	infoA, errA := os.Stat(a)
	infoB, errB := os.Stat(b)
	return errA == nil && errB == nil && os.SameFile(infoA, infoB)
}

func shellQuote(s string) string {
	if s != "" && !strings.ContainsAny(s, " \t\n'\"\\$`~;&|()<>*?[]{}#!") {
		return s
	}
	return "'" + strings.ReplaceAll(s, "'", `'\''`) + "'"
}

// splitDMSSharePicker fails on commands that need a shell to find the program, such as wrappers.
func splitDMSSharePicker(command string) (program, args string, ok bool) {
	match := dmsPickerRe.FindStringSubmatch(command)
	if match == nil {
		return "", "", false
	}
	program = shellWordPartRe.ReplaceAllStringFunc(match[1], func(part string) string {
		switch part[0] {
		case '\'', '"':
			return part[1 : len(part)-1]
		case '\\':
			return part[1:]
		}
		return part
	})
	return program, strings.TrimRight(match[2], " \t"), true
}

func sharePickerResolves(command string) bool {
	program, _, ok := splitDMSSharePicker(command)
	if !ok {
		return true
	}
	_, err := exec.LookPath(program)
	return err == nil
}

// enabledSharePicker points the user's own DMS command, if any, at the current binary.
func enabledSharePicker(command, customised, fallback string) string {
	if isDMSSharePicker(customised) {
		_, args, ok := splitDMSSharePicker(customised)
		if !ok {
			return customised
		}
		command += args
		if args != "" {
			return command
		}
	}
	return command + fallbackArgs(fallback)
}

func fallbackArgs(fallback string) string {
	if fallback == "" {
		return ""
	}
	return " --fallback " + shellQuote(fallback)
}

func isDMSSharePicker(command string) bool {
	return slices.Contains(strings.Fields(command), portalScreencastCmd.Name())
}

func readOptional(path string) (string, error) {
	data, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		return "", nil
	}
	return string(data), err
}

func configuredChooser(content string) (string, error) {
	var doc struct {
		Screencast struct {
			ChooserCmd string `toml:"chooser_cmd"`
		} `toml:"screencast"`
	}
	_, err := toml.Decode(content, &doc)
	return doc.Screencast.ChooserCmd, err
}

func chooserInLine(line string) string {
	var doc struct{ V string }
	if _, err := toml.Decode("V "+line[max(umbrielconf.EqualsIndex(line), 0):], &doc); err != nil {
		return ""
	}
	return doc.V
}

func updateSharePicker(path, command string) error {
	content, err := readOptional(path)
	if err != nil {
		return err
	}
	updated, err := setSharePicker(content, command)
	if err != nil || updated == content {
		return err
	}
	return replaceConfigFile(path, updated)
}

// setSharePicker makes command the chooser, or with an empty command puts back what it replaced.
// Arguments the user added to the DMS command survive both.
func setSharePicker(content, command string) (string, error) {
	current, err := configuredChooser(content)
	if err != nil {
		return "", err
	}
	if command == "" && !isDMSSharePicker(current) {
		return content, nil
	}

	var lines, section []string
	replaced, disabled := "", ""
	header, chooser, dotted := -1, -1, -1
	for line := range strings.SplitSeq(strings.TrimSuffix(content, "\n"), "\n") {
		if saved, ok := strings.CutPrefix(line, replacedChooserPrefix); ok {
			replaced = saved
			continue
		}
		if saved, ok := strings.CutPrefix(line, disabledChooserPrefix); ok {
			disabled = saved
			continue
		}
		code := strings.TrimSpace(umbrielconf.StripComment(line))
		if strings.HasPrefix(code, "[") && strings.HasSuffix(code, "]") {
			section = umbrielconf.KeySegments(strings.Trim(code, "[]"))
			if slices.Equal(section, []string{"screencast"}) {
				header = len(lines)
			}
		} else if eq := umbrielconf.EqualsIndex(code); eq > 0 {
			key := slices.Concat(section, umbrielconf.KeySegments(code[:eq]))
			if slices.Equal(key, []string{"screencast", "chooser_cmd"}) {
				chooser = len(lines)
			}
			if dotted < 0 && len(section) == 0 && len(key) > 1 && key[0] == "screencast" {
				dotted = len(lines)
			}
		}
		lines = append(lines, line)
	}

	fallback := current
	if isDMSSharePicker(current) {
		fallback = chooserInLine(replaced)
	}
	if command != "" {
		customised := current
		if !isDMSSharePicker(current) {
			customised = chooserInLine(disabled)
		}
		command = enabledSharePicker(command, customised, fallback)
		if command == current {
			return content, nil
		}
	} else if _, args, ok := splitDMSSharePicker(current); chooser >= 0 && (!ok || (args != "" && args != fallbackArgs(fallback))) {
		lines = slices.Insert(lines, chooser, disabledChooserPrefix+strings.TrimSpace(lines[chooser]))
		chooser++
	}

	assignment := "chooser_cmd = " + strconv.Quote(command)
	switch {
	case command == "" && chooser >= 0 && replaced != "":
		lines[chooser] = replaced
	case command == "" && chooser >= 0:
		lines = slices.Delete(lines, chooser, chooser+1)
	case command == "":
	case chooser >= 0:
		old := lines[chooser]
		// Keeps the key as written, which may be dotted.
		lines[chooser] = old[:umbrielconf.EqualsIndex(old)] + "= " + strconv.Quote(command)
		if !isDMSSharePicker(current) {
			replaced = old
		}
		if replaced != "" {
			lines = slices.Insert(lines, chooser, replacedChooserPrefix+replaced)
		}
	case header >= 0:
		lines = slices.Insert(lines, header+1, assignment)
	case dotted >= 0:
		// toml++ rejects a [screencast] table once dotted keys have defined it.
		lines = slices.Insert(lines, dotted, "screencast."+assignment)
	default:
		if strings.TrimSpace(content) == "" {
			lines = nil
		} else {
			lines = append(lines, "")
		}
		lines = append(lines, "[screencast]", assignment)
	}

	updated := strings.Join(lines, "\n") + "\n"
	result, err := configuredChooser(updated)
	if err != nil || (command != "" && result != command) || (command == "" && isDMSSharePicker(result)) {
		return "", errors.New("unsupported layout, set chooser_cmd under [screencast] by hand")
	}
	return updated, nil
}

func replaceConfigFile(path, content string) error {
	if resolved, err := filepath.EvalSymlinks(path); err == nil {
		path = resolved
	}
	mode := os.FileMode(0o644)
	if info, err := os.Stat(path); err == nil {
		mode = info.Mode().Perm()
	}
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	tmp, err := os.CreateTemp(dir, ".config.toml.*")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())

	_, err = tmp.WriteString(content)
	if cerr := tmp.Close(); err == nil {
		err = cerr
	}
	if err != nil {
		return err
	}
	if err := os.Chmod(tmp.Name(), mode); err != nil {
		return err
	}
	return os.Rename(tmp.Name(), path)
}
