// SPDX-License-Identifier: GPL-3.0-or-later
// Run with: node --test desktop/app/tests/wheel-settings.test.cjs
const test = require("node:test");
const assert = require("node:assert/strict");
const Store = require("../qml/wheel/WheelSettingsStore.js");

test("defaults expose the built-in catalogue with phone first and locked", () => {
    const s = Store.defaults();
    assert.equal(s.holdThresholdMs, 280);
    assert.equal(s.deadZone, 64);
    assert.equal(s.radius, 252);
    assert.equal(s.mode, "screen");
    assert.deepEqual(Store.enabledPageIds(s), ["phone", "taskbar", "shortcuts"]);
    assert.deepEqual(s.pages.map((p) => p.id), ["phone", "taskbar", "shortcuts", "toggles", "actions"]);
    assert.equal(s.pages.find((p) => p.id === "toggles").enabled, false);
    assert.equal(s.pages.find((p) => p.id === "actions").enabled, false);
    assert.equal(s.pages[0].id, "phone");
    assert.equal(s.pages[0].locked, true);
});

test("parse handles missing, malformed and non-object documents", () => {
    let r = Store.parse("");
    assert.equal(r.ok, true);
    assert.equal(r.missing, true);
    r = Store.parse("{bad");
    assert.equal(r.ok, false);
    assert.equal(r.settings.holdThresholdMs, 280);
    r = Store.parse("[]");
    assert.equal(r.ok, false);
});

test("parse clamps ranges and normalizes enums", () => {
    const s = Store.parse(JSON.stringify({
        triggerKey: "capslock", holdThresholdMs: 9999, deadZone: 1, radius: 9999,
        mode: "CursorFollow", defaultPhoneModule: "music"
    })).settings;
    assert.equal(s.triggerKey, "CapsLock");
    assert.equal(s.holdThresholdMs, 2000);
    assert.equal(s.deadZone, 40);
    assert.equal(s.radius, 320);
    assert.equal(s.mode, "cursor");
    assert.equal(s.defaultPhoneModule, "notifications");
});

test("unknown or duplicate pages are dropped and phone is pinned first", () => {
    const pages = Store.normalizePages([
        { id: "shortcuts" }, { id: "evil" }, { id: "phone", enabled: false },
        { id: "shortcuts", enabled: false }, { id: "taskbar", enabled: false }
    ]);
    assert.deepEqual(pages.map((p) => p.id), ["phone", "shortcuts", "taskbar", "toggles", "actions"]);
    assert.equal(pages[0].enabled, true);
    assert.equal(pages[1].enabled, true);
    assert.equal(pages[2].enabled, false);
});

test("setPageEnabled cannot disable the locked phone page", () => {
    let s = Store.defaults();
    s = Store.setPageEnabled(s, "phone", false);
    assert.equal(s.pages[0].enabled, true);
    s = Store.setPageEnabled(s, "taskbar", false);
    assert.deepEqual(Store.enabledPageIds(s), ["phone", "shortcuts"]);
});

test("movePage keeps phone first and clamps to the end", () => {
    let s = Store.defaults();
    s = Store.movePage(s, "phone", 2);
    assert.deepEqual(s.pages.map((p) => p.id), ["phone", "taskbar", "shortcuts", "toggles", "actions"]);
    s = Store.movePage(s, "shortcuts", 0);
    assert.deepEqual(s.pages.map((p) => p.id), ["phone", "shortcuts", "taskbar", "toggles", "actions"]);
    s = Store.movePage(s, "shortcuts", 99);
    assert.deepEqual(s.pages.map((p) => p.id), ["phone", "taskbar", "toggles", "actions", "shortcuts"]);
    s = Store.movePage(s, "nope", 1);
    assert.deepEqual(s.pages.map((p) => p.id), ["phone", "taskbar", "toggles", "actions", "shortcuts"]);
});

test("withChanges applies a patch and serializes a valid round trip", () => {
    let s = Store.withChanges(Store.defaults(), { holdThresholdMs: 340, mode: "cursor" });
    assert.equal(s.holdThresholdMs, 340);
    assert.equal(s.mode, "cursor");
    const raw = Store.serialize(s);
    const parsed = Store.parse(raw).settings;
    assert.deepEqual(parsed.pages.map((p) => p.id), ["phone", "taskbar", "shortcuts", "toggles", "actions"]);
    assert.equal(parsed.holdThresholdMs, 340);
    assert.equal(parsed.mode, "cursor");
});

test("withPages accepts panel-style descriptors and enforces the catalogue", () => {
    const s = Store.withPages(Store.defaults(), [
        { id: "shortcuts", enabled: true, locked: false }, { id: "evil", enabled: true },
        { id: "taskbar", enabled: false, locked: false }, { id: "phone", enabled: true, locked: true }
    ]);
    assert.deepEqual(s.pages.map((p) => p.id), ["phone", "shortcuts", "taskbar", "toggles", "actions"]);
    assert.deepEqual(Store.enabledPageIds(s), ["phone", "shortcuts"]);
});

test("withPages accepts a QML-style array-like list without resetting pages", () => {
    // QML delivers a JS array as a QVariantList (array-like) across a var
    // signal; Array.isArray is false for that value.
    const qmlList = {
        length: 5,
        0: { id: "phone", enabled: true, locked: true },
        1: { id: "taskbar", enabled: true },
        2: { id: "shortcuts", enabled: false },
        3: { id: "toggles", enabled: true },
        4: { id: "actions", enabled: false }
    };
    const s = Store.withPages(Store.defaults(), qmlList);
    assert.deepEqual(s.pages.map((p) => p.id), ["phone", "taskbar", "shortcuts", "toggles", "actions"]);
    assert.deepEqual(s.pages.map((p) => p.enabled), [true, true, false, true, false]);
    assert.deepEqual(Store.enabledPageIds(s), ["phone", "taskbar", "toggles"]);
});
