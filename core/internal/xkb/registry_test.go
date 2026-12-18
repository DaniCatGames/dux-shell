package xkb

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/require"
)

const baseXML = `<?xml version="1.0" encoding="UTF-8"?>
<xkbConfigRegistry version="1.1">
  <modelList>
    <model><configItem><name>pc105</name><description>Generic 105-key PC</description><vendor>Generic</vendor></configItem></model>
  </modelList>
  <layoutList>
    <layout>
      <configItem>
        <name>de</name>
        <shortDescription>de</shortDescription>
        <description>German</description>
        <countryList><iso3166Id>DE</iso3166Id></countryList>
        <languageList><iso639Id>ger</iso639Id></languageList>
      </configItem>
      <variantList>
        <variant><configItem><name>nodeadkeys</name><description>German (no dead keys)</description></configItem></variant>
        <variant><configItem><name>hu</name><description>German (with Hungarian letters)</description><languageList><iso639Id>hun</iso639Id></languageList></configItem></variant>
      </variantList>
    </layout>
  </layoutList>
  <optionList>
    <group allowMultipleSelection="true">
      <configItem><name>grp</name><description>Switching to another layout</description></configItem>
      <option><configItem><name>grp:caps_toggle</name><description>Caps Lock</description></configItem></option>
    </group>
  </optionList>
</xkbConfigRegistry>`

const extrasXML = `<?xml version="1.0" encoding="UTF-8"?>
<xkbConfigRegistry version="1.1">
  <layoutList>
    <layout>
      <configItem><name>de</name></configItem>
      <variantList>
        <variant><configItem popularity="exotic"><name>ru</name><description>German (with Russian)</description></configItem></variant>
      </variantList>
    </layout>
    <layout>
      <configItem popularity="exotic"><name>apl</name><description>APL</description></configItem>
    </layout>
  </layoutList>
  <optionList>
    <group allowMultipleSelection="true">
      <configItem><name>grp</name></configItem>
      <option><configItem><name>grp:win_switch</name><description>Any Win (while pressed)</description></configItem></option>
    </group>
  </optionList>
</xkbConfigRegistry>`

func writeRules(t *testing.T, files map[string]string) string {
	t.Helper()
	dir := t.TempDir()
	require.NoError(t, os.MkdirAll(filepath.Join(dir, "rules"), 0o755))
	for name, content := range files {
		require.NoError(t, os.WriteFile(filepath.Join(dir, "rules", name), []byte(content), 0o644))
	}
	return dir
}

func TestLoadDirMergesExtras(t *testing.T) {
	reg, err := LoadDir(writeRules(t, map[string]string{"evdev.xml": baseXML, "evdev.extras.xml": extrasXML}))
	require.NoError(t, err)

	require.Len(t, reg.Layouts, 2)
	de := reg.Layouts[0]
	require.Equal(t, "German", de.Description)
	require.False(t, de.Extra)
	require.Len(t, de.Variants, 3)

	nodead := de.Variants[0]
	require.Equal(t, []string{"ger"}, nodead.Languages)
	require.Equal(t, []string{"DE"}, nodead.Countries)
	require.Equal(t, "de", nodead.ShortDescription)
	require.Equal(t, []string{"hun"}, de.Variants[1].Languages)
	require.True(t, de.Variants[2].Extra)

	require.True(t, reg.Layouts[1].Extra)
	require.Len(t, reg.OptionGroups, 1)
	require.Len(t, reg.OptionGroups[0].Options, 2)
	require.Equal(t, "Switching to another layout", reg.OptionGroups[0].Description)
}

func TestLoadDirWithoutExtras(t *testing.T) {
	reg, err := LoadDir(writeRules(t, map[string]string{"evdev.xml": baseXML}))
	require.NoError(t, err)
	require.Len(t, reg.Layouts, 1)
}

func TestDescribe(t *testing.T) {
	reg, err := LoadDir(writeRules(t, map[string]string{"evdev.xml": baseXML}))
	require.NoError(t, err)
	require.Equal(t,
		[]string{"German", "German (no dead keys)", "", ""},
		reg.Describe([]string{"de", "de", "de", "xx"}, []string{"", "nodeadkeys", "missing"}))
}
