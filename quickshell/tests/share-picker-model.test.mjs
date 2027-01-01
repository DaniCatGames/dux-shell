import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const model = loadScript(new URL("../Common/SharePickerModel.js", import.meta.url));
const plain = value => JSON.parse(JSON.stringify(value));
const request = overrides => model.parseRequest(JSON.stringify({
    multiple: false,
    types: ["monitor", "window"],
    outputs: [{ name: "DP-1", focused: false }, { name: "DP-2", focused: true }],
    windows: [{ identifier: "abc", app_id: "kitty", title: "" }],
    ...overrides
}));

test("sources of a type the app did not ask for are not offered", () => {
    assert.deepEqual(plain(request({ types: ["monitor"] }).sources.map(source => source.kind)), ["monitor", "monitor"]);
    assert.deepEqual(plain(request({ types: ["window"] }).sources.map(source => source.key)), ["window:abc"]);
});

test("the focused screen starts selected only when one source is wanted", () => {
    assert.deepEqual(plain(model.initialSelection(request())), ["monitor:DP-2"]);
    assert.deepEqual(plain(model.initialSelection(request({ multiple: true }))), []);
    assert.deepEqual(plain(model.initialSelection(request({ types: ["window"] }))), []);
});

test("picking replaces a single choice and toggles several", () => {
    assert.deepEqual(plain(model.select(["a"], "b", false)), ["b"]);
    assert.deepEqual(plain(model.select(["a"], "b", true)), ["a", "b"]);
    assert.deepEqual(plain(model.select(["a", "b"], "a", true)), ["b"]);
});

test("a region is offered only when the portal takes one of a screen", () => {
    assert.deepEqual(plain(request({ region: true }).kinds), ["monitor", "window", "region"]);
    assert.deepEqual(plain(request({ region: true, types: ["window"] }).kinds), ["window"]);
    assert.deepEqual(plain(request().kinds), ["monitor", "window"]);
});

test("a region is sent in whole pixels without moving its far edge", () => {
    assert.deepEqual(plain(model.regionResponse("DP-1", { x: 10.4, y: 20.6, width: 100.3, height: 50.2 })), {
        selections: [{ kind: "region", output: "DP-1", x: 10, y: 21, width: 101, height: 50 }]
    });
});

test("windows are found by title or app", () => {
    const windows = request({ windows: [{ identifier: "a", app_id: "kitty", title: "notes" }, { identifier: "b", app_id: "zen", title: "Video" }] });
    const found = query => plain(model.visibleSources(windows, "window", query).map(source => source.identifier));
    assert.deepEqual(found("KIT"), ["a"]);
    assert.deepEqual(found(" video "), ["b"]);
    assert.deepEqual(found(""), ["a", "b"]);
});

test("a single choice that is no longer shown is dropped", () => {
    const windows = model.visibleSources(request(), "window", "");
    assert.deepEqual(plain(model.keepVisible(["monitor:DP-2"], windows, false)), []);
    assert.deepEqual(plain(model.keepVisible(["window:abc"], windows, false)), ["window:abc"]);
    assert.deepEqual(plain(model.keepVisible(["monitor:DP-2"], windows, true)), ["monitor:DP-2"]);
});

test("the reply uses the portal's selection format", () => {
    assert.deepEqual(plain(model.response(request({ multiple: true }), ["window:abc", "monitor:DP-1"])), {
        selections: [{ kind: "monitor", output: "DP-1" }, { kind: "window", identifier: "abc" }]
    });
    assert.deepEqual(plain(model.response(null, [])), { selections: [] });
});

test("an unreadable request is rejected", () => {
    assert.equal(model.parseRequest("not json"), null);
});
