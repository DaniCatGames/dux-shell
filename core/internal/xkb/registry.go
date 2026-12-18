package xkb

import (
	"encoding/xml"
	"errors"
	"fmt"
	"os"
	"path/filepath"
)

type Variant struct {
	Name             string   `json:"name"`
	Description      string   `json:"description"`
	ShortDescription string   `json:"shortDescription,omitempty"`
	Languages        []string `json:"languages"`
	Countries        []string `json:"countries"`
	Extra            bool     `json:"extra,omitempty"`
}

type Layout struct {
	Variant
	Variants []Variant `json:"variants"`
}

type Model struct {
	Name        string `json:"name"`
	Description string `json:"description"`
	Vendor      string `json:"vendor,omitempty"`
}

type Option struct {
	Name        string `json:"name"`
	Description string `json:"description"`
}

type OptionGroup struct {
	Name        string   `json:"name"`
	Description string   `json:"description"`
	Multiple    bool     `json:"multiple"`
	Options     []Option `json:"options"`
}

type Registry struct {
	Layouts      []Layout      `json:"layouts"`
	Models       []Model       `json:"models"`
	OptionGroups []OptionGroup `json:"optionGroups"`
}

type xmlItem struct {
	Name             string   `xml:"configItem>name"`
	Description      string   `xml:"configItem>description"`
	ShortDescription string   `xml:"configItem>shortDescription"`
	Vendor           string   `xml:"configItem>vendor"`
	Countries        []string `xml:"configItem>countryList>iso3166Id"`
	Languages        []string `xml:"configItem>languageList>iso639Id"`
}

type xmlLayout struct {
	xmlItem
	Variants []xmlItem `xml:"variantList>variant"`
}

type xmlGroup struct {
	xmlItem
	Multiple bool      `xml:"allowMultipleSelection,attr"`
	Options  []xmlItem `xml:"option"`
}

type xmlRegistry struct {
	Models  []xmlItem   `xml:"modelList>model"`
	Layouts []xmlLayout `xml:"layoutList>layout"`
	Groups  []xmlGroup  `xml:"optionList>group"`
}

var ErrNoRules = errors.New("xkb rules not found")

// The paths libxkbcommon itself is usually built with; NixOS has no /usr/share.
var rulesDirs = []string{"/usr/share/X11/xkb", "/run/current-system/sw/share/X11/xkb"}

func FindRulesDir() (string, error) {
	dirs := rulesDirs
	if root := os.Getenv("XKB_CONFIG_ROOT"); root != "" {
		dirs = append([]string{root}, dirs...)
	}
	for _, dir := range dirs {
		if _, err := os.Stat(filepath.Join(dir, "rules", "evdev.xml")); err == nil {
			return dir, nil
		}
	}
	return "", ErrNoRules
}

func Load() (*Registry, error) {
	dir, err := FindRulesDir()
	if err != nil {
		return nil, err
	}
	return LoadDir(dir)
}

// LoadDir reads evdev.xml and merges evdev.extras.xml into it, marking what
// only the extras add.
func LoadDir(dir string) (*Registry, error) {
	base, err := readRegistry(filepath.Join(dir, "rules", "evdev.xml"))
	if err != nil {
		return nil, err
	}
	reg := &Registry{}
	reg.merge(base, false)

	extras, err := readRegistry(filepath.Join(dir, "rules", "evdev.extras.xml"))
	switch {
	case err == nil:
		reg.merge(extras, true)
	case !errors.Is(err, os.ErrNotExist):
		return nil, err
	}
	return reg, nil
}

func readRegistry(path string) (*xmlRegistry, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var raw xmlRegistry
	if err := xml.Unmarshal(data, &raw); err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	return &raw, nil
}

func (r *Registry) merge(raw *xmlRegistry, extra bool) {
	for _, m := range raw.Models {
		r.Models = append(r.Models, Model{Name: m.Name, Description: m.Description, Vendor: m.Vendor})
	}

	layoutAt := make(map[string]int, len(r.Layouts))
	for i, l := range r.Layouts {
		layoutAt[l.Name] = i
	}
	for _, xl := range raw.Layouts {
		i, ok := layoutAt[xl.Name]
		if !ok {
			i = len(r.Layouts)
			layoutAt[xl.Name] = i
			r.Layouts = append(r.Layouts, Layout{Variant: toVariant(xl.xmlItem, extra, nil), Variants: []Variant{}})
		}
		parent := &r.Layouts[i]
		for _, xv := range xl.Variants {
			parent.Variants = append(parent.Variants, toVariant(xv, extra, &parent.Variant))
		}
	}

	groupAt := make(map[string]int, len(r.OptionGroups))
	for i, g := range r.OptionGroups {
		groupAt[g.Name] = i
	}
	for _, xg := range raw.Groups {
		i, ok := groupAt[xg.Name]
		if !ok {
			i = len(r.OptionGroups)
			groupAt[xg.Name] = i
			r.OptionGroups = append(r.OptionGroups, OptionGroup{Name: xg.Name, Description: xg.Description, Multiple: xg.Multiple, Options: []Option{}})
		}
		for _, o := range xg.Options {
			r.OptionGroups[i].Options = append(r.OptionGroups[i].Options, Option{Name: o.Name, Description: o.Description})
		}
	}
}

// A variant without its own language or country list belongs to its layout's.
func toVariant(item xmlItem, extra bool, parent *Variant) Variant {
	v := Variant{
		Name:             item.Name,
		Description:      item.Description,
		ShortDescription: item.ShortDescription,
		Languages:        nonNil(item.Languages),
		Countries:        nonNil(item.Countries),
		Extra:            extra,
	}
	if parent == nil {
		return v
	}
	if len(v.Languages) == 0 {
		v.Languages = parent.Languages
	}
	if len(v.Countries) == 0 {
		v.Countries = parent.Countries
	}
	if v.ShortDescription == "" {
		v.ShortDescription = parent.ShortDescription
	}
	return v
}

func nonNil(s []string) []string {
	if s == nil {
		return []string{}
	}
	return s
}

// Describe returns the description of each layout and its variant at the same
// position, or "" for a pair the registry does not know.
func (r *Registry) Describe(layouts, variants []string) []string {
	out := make([]string, len(layouts))
	for i, name := range layouts {
		variant := ""
		if i < len(variants) {
			variant = variants[i]
		}
		out[i] = r.describe(name, variant)
	}
	return out
}

func (r *Registry) describe(layout, variant string) string {
	for _, l := range r.Layouts {
		if l.Name != layout {
			continue
		}
		if variant == "" {
			return l.Description
		}
		for _, v := range l.Variants {
			if v.Name == variant {
				return v.Description
			}
		}
		return ""
	}
	return ""
}
