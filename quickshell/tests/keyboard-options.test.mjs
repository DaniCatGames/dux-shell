import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const options = loadScript(new URL("../Common/KeyboardOptions.js", import.meta.url));

const unrelated = "terminate:ctrl_alt_bksp,lv3:ralt_switch";

for (const group of ["switchShortcut", "capsLock", "compose", "altSuper"]) {
    test(`${group} round trips every value and keeps other options`, () => {
        for (const from of options.values(group)) {
            const start = options.withValue(group, unrelated, from);
            for (const to of options.values(group)) {
                const result = options.withValue(group, start, to);
                assert.equal(options.valueFor(group, result), to);
                assert.equal(result.split(",").filter(o => unrelated.includes(o)).join(), unrelated);
            }
        }
    });
}

test("a value replaces its group in place", () => {
    assert.equal(options.withValue("compose", "a:x,compose:ralt,b:y", "compose:menu"), "a:x,compose:menu,b:y");
    assert.equal(options.withValue("switchShortcut", "a:x,grp:win_space_toggle", ""), "a:x");
    assert.equal(options.valueFor("switchShortcut", " grp:win_space_toggle "), "grp:win_space_toggle");
});

test("Caps Lock keeps only its last job", () => {
    const composeOnCaps = options.withValue("compose", "ctrl:nocaps,altwin:swap_alt_win", "compose:caps");
    assert.equal(composeOnCaps, "altwin:swap_alt_win,compose:caps");
    const shortcutOnCaps = options.withValue("switchShortcut", composeOnCaps, "grp:caps_toggle");
    assert.equal(shortcutOnCaps, "altwin:swap_alt_win,grp:caps_toggle");
    assert.equal(options.withValue("capsLock", shortcutOnCaps, "caps:escape"), "altwin:swap_alt_win,caps:escape");
    assert.equal(options.withValue("capsLock", "grp:caps_toggle", ""), "grp:caps_toggle");
});

test("models keep a value missing from the registry", () => {
    const registry = { models: [{ name: "pc105", description: "Generic 105-key PC" }, { name: "apple", description: "Apple" }] };
    assert.equal(options.models(registry, "pc105").map(m => m.name).join(), "apple,pc105");
    assert.equal(options.models(registry, "custom").map(m => m.name).join(), "apple,pc105,custom");
    assert.equal(options.models(null, "").length, 0);
});
