import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const layouts = loadScript(new URL("../Common/KeyboardLayouts.js", import.meta.url));

const roundTrips = [
    ["us,de", "", "us,de", ""],
    ["us,de", ",nodeadkeys", "us,de", ",nodeadkeys"],
    ["us,de", "intl,", "us,de", "intl"],
    ["us", "dvorak,extra", "us", "dvorak"],
    [" us , de ", " , nodeadkeys", "us,de", ",nodeadkeys"],
    ["us,,de", "intl,x,nodeadkeys", "us,de", "intl,nodeadkeys"],
    ["", "dvorak", "", ""]
];

for (const [inLayouts, inVariants, outLayouts, outVariants] of roundTrips) {
    test(`round trip ${JSON.stringify(inLayouts)} + ${JSON.stringify(inVariants)}`, () => {
        const result = layouts.serialize(layouts.parse(inLayouts, inVariants));
        assert.equal(result.layouts, outLayouts);
        assert.equal(result.variants, outVariants);
    });
}

test("reordering or removing a layout keeps its variant", () => {
    const list = layouts.parse("us,de,fr", ",nodeadkeys");
    assert.deepEqual({ ...layouts.serialize([1, 0, 2].map(i => list[i])) }, { layouts: "de,us,fr", variants: "nodeadkeys" });
    assert.deepEqual({ ...layouts.serialize(layouts.remove(list, 0)) }, { layouts: "de,fr", variants: "nodeadkeys" });
});

test("xkbNames normalizes the raw settings and needs a layout", () => {
    assert.deepEqual({ ...layouts.xkbNames(" us , de", " , nodeadkeys", " pc105 ", " grp:alt_shift_toggle, ,ctrl:nocaps ") },
        { layout: "us,de", variant: ",nodeadkeys", model: "pc105", options: "grp:alt_shift_toggle,ctrl:nocaps" });
    assert.equal(layouts.xkbNames(" , ", "dvorak", "pc105", "ctrl:nocaps"), null);
});

test("describe falls back to empty for unknown pairs", () => {
    const registry = { layouts: [{ name: "de", description: "German", variants: [{ name: "nodeadkeys", description: "German (no dead keys)" }] }] };
    assert.deepEqual(
        [{ layout: "de", variant: "" }, { layout: "de", variant: "nodeadkeys" }, { layout: "de", variant: "x" }, { layout: "xx", variant: "" }].map(e => layouts.describe(registry, e)),
        ["German", "German (no dead keys)", "", ""]);
});

test("picker suggests the system layout and layouts named after a locale territory", () => {
    const registry = {
        layouts: [
            { name: "us", description: "English (US)", variants: [{ name: "intl", description: "English (US, intl.)" }] },
            { name: "nl", description: "Dutch", variants: [{ name: "mac", description: "Dutch (Macintosh)" }] },
            { name: "latam", description: "Spanish (Latin American)", variants: [] },
            { name: "eu", description: "EurKEY (US)", extra: true, variants: [] },
            { name: "de", description: "German", variants: [{ name: "nodeadkeys", description: "German (no dead keys)" }] }
        ]
    };
    const locale = { LANG: "en_US.UTF-8", LC_TIME: "nl_NL.UTF-8", LC_PAPER: "nl_NL.UTF-8", LANGUAGE: "en" };
    const entries = layouts.pickerEntries(registry, [], layouts.parse("de", "nodeadkeys"), layouts.territories(locale));
    assert.deepEqual(JSON.parse(JSON.stringify(entries.filter(e => e.suggested).map(e => layouts.code(e)))), ["de, nodeadkeys", "nl", "us"]);
    assert.equal(entries[entries.length - 1].layout, "eu");
    assert.equal(layouts.pickerEntries(registry, layouts.parse("us", ""), [], ["us"]).some(e => e.layout === "us" && !e.variant), false);
});
