package main

import (
	"os"
	"path/filepath"
	"testing"
)

const testPicker = "/usr/bin/dms portal-screencast"

func TestSetSharePickerRoundTrip(t *testing.T) {
	for name, tc := range map[string]struct{ before, enabled, disabled string }{
		"no file": {
			"",
			"[screencast]\nchooser_cmd = \"/usr/bin/dms portal-screencast\"\n",
			"[screencast]\n",
		},
		"other settings": {
			"[screencast] # mine\nmax_fps = 30\n\n[screenshot]\ncmd = \"grim\"\n",
			"[screencast] # mine\nchooser_cmd = \"/usr/bin/dms portal-screencast\"\nmax_fps = 30\n\n[screenshot]\ncmd = \"grim\"\n",
			"[screencast] # mine\nmax_fps = 30\n\n[screenshot]\ncmd = \"grim\"\n",
		},
		"custom chooser": {
			"[screencast]\nchooser_cmd = \"my-picker\" # nice\n",
			"[screencast]\n# Replaced by DMS: chooser_cmd = \"my-picker\" # nice\nchooser_cmd = \"/usr/bin/dms portal-screencast --fallback my-picker\"\n",
			"[screencast]\nchooser_cmd = \"my-picker\" # nice\n",
		},
		"dotted key": {
			"screencast.chooser_cmd = \"my-picker\"\n",
			"# Replaced by DMS: screencast.chooser_cmd = \"my-picker\"\nscreencast.chooser_cmd = \"/usr/bin/dms portal-screencast --fallback my-picker\"\n",
			"screencast.chooser_cmd = \"my-picker\"\n",
		},
		"dotted keys without a chooser": {
			"screencast.max_fps = 30\n\n[screenshot]\ncmd = \"grim\"\n",
			"screencast.chooser_cmd = \"/usr/bin/dms portal-screencast\"\nscreencast.max_fps = 30\n\n[screenshot]\ncmd = \"grim\"\n",
			"screencast.max_fps = 30\n\n[screenshot]\ncmd = \"grim\"\n",
		},
		"chooser with arguments": {
			"[screencast]\nchooser_cmd = \"my-picker --x\"\n",
			"[screencast]\n# Replaced by DMS: chooser_cmd = \"my-picker --x\"\nchooser_cmd = \"/usr/bin/dms portal-screencast --fallback 'my-picker --x'\"\n",
			"[screencast]\nchooser_cmd = \"my-picker --x\"\n",
		},
	} {
		t.Run(name, func(t *testing.T) {
			enabled, err := setSharePicker(tc.before, testPicker)
			if err != nil || enabled != tc.enabled {
				t.Fatalf("enable = %q, %v", enabled, err)
			}
			disabled, err := setSharePicker(enabled, "")
			if err != nil || disabled != tc.disabled {
				t.Fatalf("disable = %q, %v", disabled, err)
			}
		})
	}
}

func TestSetSharePickerKeepsReplacedChooserWhenDMSMoves(t *testing.T) {
	const before = "[screencast]\nchooser_cmd = \"my-picker\"\n"
	content := before
	for _, command := range []string{"/old/dms portal-screencast", testPicker, ""} {
		var err error
		if content, err = setSharePicker(content, command); err != nil {
			t.Fatal(err)
		}
	}
	if content != before {
		t.Fatalf("got %q", content)
	}
}

func TestSetSharePickerLeavesOtherChooserOnDisable(t *testing.T) {
	const content = "[screencast]\nchooser_cmd = \"my-picker\"\n"
	if got, err := setSharePicker(content, ""); err != nil || got != content {
		t.Fatalf("got %q, %v", got, err)
	}
}

func TestSetSharePickerRefusesWhatItCannotEdit(t *testing.T) {
	for _, content := range []string{"screencast = { max_fps = 30 }\n", "[screencast\n"} {
		if got, err := setSharePicker(content, testPicker); err == nil {
			t.Errorf("%q became %q", content, got)
		}
	}
}

func TestUpdateSharePickerWritesThroughSymlink(t *testing.T) {
	dir := t.TempDir()
	target, link := filepath.Join(dir, "dotfiles.toml"), filepath.Join(dir, "config.toml")
	writeConfigFile(t, target, "[screencast]\n")
	if err := os.Symlink(target, link); err != nil {
		t.Fatal(err)
	}
	if err := updateSharePicker(link, testPicker); err != nil {
		t.Fatal(err)
	}
	content, _ := readOptional(target)
	if chooser, _ := configuredChooser(content); chooser != testPicker {
		t.Fatalf("target has %q", content)
	}
}

func TestSetSharePickerKeepsCustomArguments(t *testing.T) {
	for command, want := range map[string]string{
		"/old/dms portal-screencast --fallback /opt/my-picker":   testPicker + " --fallback /opt/my-picker",
		"'/old dir/dms' portal-screencast --fallback '/opt/a b'": testPicker + " --fallback '/opt/a b'",
		"env DEBUG=1 dms portal-screencast":                      "env DEBUG=1 dms portal-screencast",
	} {
		content := "[screencast]\nchooser_cmd = \"" + command + "\"\n"
		direct, err := setSharePicker(content, testPicker)
		if got, _ := configuredChooser(direct); err != nil || got != want {
			t.Errorf("enable over %q = %q, %v", command, got, err)
		}
		off, err := setSharePicker(content, "")
		if got, _ := configuredChooser(off); err != nil || got != "" {
			t.Errorf("disable %q = %q, %v", command, got, err)
		}
		on, err := setSharePicker(off, testPicker)
		if got, _ := configuredChooser(on); err != nil || got != want {
			t.Errorf("disable and enable %q = %q, %v", command, got, err)
		}
	}
}

func TestSharePickerResolves(t *testing.T) {
	dir := filepath.Join(t.TempDir(), "it's here")
	if err := os.Mkdir(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	binary := filepath.Join(dir, "dms")
	command := shellQuote(binary) + " portal-screencast --fallback x"
	if sharePickerResolves(command) {
		t.Error("missing binary resolves")
	}
	if err := os.WriteFile(binary, nil, 0o755); err != nil {
		t.Fatal(err)
	}
	if !sharePickerResolves(command) {
		t.Error("existing binary does not resolve")
	}
}
