/*
 * Node tests for the taskbar-apps model and system-shortcuts settings model.
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Run with the workspace's bundled Node 22 (no npm packages):
 *   .tools\node-v22.14.0-win-x64\node.exe --test desktop/app/tests/taskbar-shortcuts.test.cjs
 *
 * These cover pure JavaScript only. The Windows UI Automation read and the
 * shell launch calls in desktop/app/src/win/taskbar_apps.rs need a Windows
 * build/runtime and are not exercised here. Every app list below is synthetic
 * test input and never returned by the production model without a snapshot.
 */

const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const WHEEL_DIR = path.join(__dirname, "..", "qml", "wheel");
const Taskbar = require(path.join(WHEEL_DIR, "TaskbarModel.js"));
const WheelCore = require(path.join(WHEEL_DIR, "WheelCore.js"));

/**
 * Load ShortcutStore.js the way QML does: the `.import "WheelCore.js" as
 * WheelCore` directive is a QML-JS-only syntax, so translate that one line to
 * require() and run the otherwise unchanged script with a CommonJS module.
 */
function loadShortcutStore() {
    const file = path.join(WHEEL_DIR, "ShortcutStore.js");
    const dir = path.dirname(file);
    const transformed = fs.readFileSync(file, "utf8").split(/\r?\n/).map((line) => {
        if (/^\.pragma\s+library\s*$/.test(line.trim())) return "";
        const match = /^\.import\s+"([^"]+)"\s+as\s+([A-Za-z_$][\w$]*)\s*$/.exec(line.trim());
        if (!match) return line;
        return "var " + match[2] + " = require(" + JSON.stringify(path.resolve(dir, match[1])) + ");";
    }).join("\n");
    const module = { exports: {} };
    const fn = new Function("module", "exports", "require", "__filename", "__dirname", transformed);
    fn(module, module.exports, (id) => require(path.resolve(dir, id)), file, dir);
    return module.exports;
}

const Store = loadShortcutStore();

function makeEntry(overrides) {
    return Object.assign({ name: "记事本", target: "notepad.exe", arguments: "", iconPath: "" }, overrides || {});
}

function snapshot(apps, extra) {
    return JSON.stringify(Object.assign({ apps: apps, capturedAt: 1790000000000, error: null, fromCache: false }, extra || {}));
}

/* =====================================================================================
 * TaskbarModel: the taskbar name parser
 * =================================================================================== */

test("TaskbarModel: page ids and kinds follow the lead-confirmed shell contract", () => {
    assert.equal(Taskbar.PAGE_ID, "taskbar");
    assert.equal(Taskbar.ITEM_KIND, "taskbar-app");
    assert.equal(Taskbar.buildPage(null).id, "taskbar");
    assert.equal(Taskbar.buildPage(null).title, "任务栏应用");
});

test("TaskbarModel: parses the localized running/pinned suffixes Windows 11 appends", () => {
    assert.deepEqual(Taskbar.parseTaskbarName("微信 - 1 个运行窗口 已固定"), {
        displayName: "微信", isPinned: true, isRunning: true, windowCount: 1, rawName: "微信 - 1 个运行窗口 已固定"
    });
    assert.equal(Taskbar.parseTaskbarName("文件资源管理器 - 2 个运行窗口").displayName, "文件资源管理器");
    assert.equal(Taskbar.parseTaskbarName("File Explorer 已固定").isPinned, true);
    assert.deepEqual(
        (({ displayName, isPinned, isRunning, windowCount }) => ({ displayName, isPinned, isRunning, windowCount }))(
            Taskbar.parseTaskbarName("Notepad - 3 running windows")),
        { displayName: "Notepad", isPinned: false, isRunning: true, windowCount: 3 });
    assert.equal(Taskbar.parseTaskbarName("Calculator – 1 open window").displayName, "Calculator");
    assert.equal(Taskbar.parseTaskbarName("微信 - 1 个运行窗口 已钉选").displayName, "微信");
});

test("TaskbarModel: handles the pinned marker in either order and does not lose the name", () => {
    const parsed = Taskbar.parseTaskbarName("微信 已固定 - 1 个运行窗口");
    assert.equal(parsed.displayName, "微信");
    assert.equal(parsed.isPinned, true);
    assert.equal(parsed.isRunning, true);
    assert.equal(parsed.windowCount, 1);
    assert.equal(Taskbar.parseTaskbarName("已固定").displayName, "已固定");
});

test("TaskbarModel: fallback name and ordinary titles", () => {
    assert.equal(Taskbar.parseTaskbarName("   ").displayName, "任务栏应用");
    assert.equal(Taskbar.parseTaskbarName("").isPinned, false);
    assert.equal(Taskbar.parseTaskbarName("Microsoft Store").displayName, "Microsoft Store");
    assert.equal(Taskbar.parseTaskbarName(" 微信 ").rawName, "微信");
    assert.equal(Taskbar.parseTaskbarName("App - title").displayName, "App - title");
    assert.equal(Taskbar.parseTaskbarName(null).displayName, "任务栏应用");
});

/* =====================================================================================
 * TaskbarModel: snapshot decoding (never invents data)
 * =================================================================================== */

test("TaskbarModel: decode accepts the bridge envelope and preserves UIA order", () => {
    const state = Taskbar.decode(snapshot([
        { appId: "A", rawName: "微信 - 1 个运行窗口 已固定", displayName: "微信", isPinned: true, isRunning: true, windowCount: 1 },
        { appId: "B", rawName: "Notepad 已固定", displayName: "Notepad", isPinned: true, isRunning: false, windowCount: 0 }
    ]));
    assert.equal(state.ok, true);
    assert.equal(state.apps.length, 2);
    assert.deepEqual(state.apps.map((a) => a.appId), ["A", "B"]);
    assert.equal(state.apps[0].displayName, "微信");
    assert.equal(state.apps[0].windowCount, 1);
    assert.equal(state.fromCache, false);
    assert.equal(state.error, "");
    assert.equal(state.capturedAt, 1790000000000);
});

test("TaskbarModel: raw names fill missing displayName/flags (same parser as Rust)", () => {
    const state = Taskbar.decode(snapshot([{ appId: "x", rawName: "Calculator - 2 running windows 已固定" }]));
    assert.equal(state.apps[0].displayName, "Calculator");
    assert.equal(state.apps[0].isPinned, true);
    assert.equal(state.apps[0].isRunning, true);
    assert.equal(state.apps[0].windowCount, 2);
});

test("TaskbarModel: a decoded snapshot is idempotent and snake_case/bare arrays work", () => {
    const once = Taskbar.decode(snapshot([{ appId: "A", rawName: "微信 已固定", displayName: "微信", isPinned: true, isRunning: false, windowCount: 0 }]));
    const twice = Taskbar.decode(once);
    assert.deepEqual(twice.apps.map((a) => a.appId), ["A"]);
    const snake = Taskbar.decode('[{"app_id":"S","raw_name":"Terminal 已固定","is_pinned":true,"window_count":2}]');
    assert.equal(snake.apps[0].appId, "S");
    assert.equal(snake.apps[0].windowCount, 2);
    assert.equal(snake.apps[0].isPinned, true);
});

test("TaskbarModel: duplicate Appids keep the first; entries without an Appid are skipped", () => {
    const state = Taskbar.decode([
        { appId: "dup", rawName: "First" },
        { appId: "DUP", rawName: "Second" },
        { rawName: "No id" },
        { appId: "  ", rawName: "Blank id" },
        null
    ]);
    assert.equal(state.apps.length, 1);
    assert.equal(state.apps[0].displayName, "First");
});

test("TaskbarModel: no snapshot or an invalid snapshot yields no fabricated apps and an error", () => {
    const none = Taskbar.decode(null);
    assert.equal(none.ok, true);
    assert.deepEqual(none.apps, []);
    assert.equal(none.empty, true);
    const bad = Taskbar.decode("{not json");
    assert.equal(bad.ok, false);
    assert.deepEqual(bad.apps, []);
    assert.match(bad.error, /JSON/);
    const wrong = Taskbar.decode(JSON.stringify({ apps: "nope" }));
    assert.deepEqual(wrong.apps, []);
    assert.equal(Taskbar.decode(42).ok, false);
});

test("TaskbarModel: UIA may return zero apps; that is an empty page, not an error", () => {
    const page = Taskbar.buildPage(snapshot([]));
    assert.equal(page.id, "taskbar");
    assert.deepEqual(page.items, []);
    assert.equal(page.empty, true);
    assert.equal(page.error, "");
});

test("TaskbarModel: fromCache and error travel with the apps for a visible stale marker", () => {
    const page = Taskbar.buildPage(snapshot([{ appId: "A", rawName: "微信" }],
        { error: "UIA unavailable", fromCache: true }));
    assert.equal(page.fromCache, true);
    assert.equal(page.error, "UIA unavailable");
    assert.equal(page.items.length, 1);
});

test("TaskbarModel: icons accept base64 iconPng or safe iconUrl, and reject non-image URLs", () => {
    const state = Taskbar.decode([
        { appId: "A", rawName: "A", iconPng: "iVBORw0KGgo=" },
        { appId: "B", rawName: "B", iconUrl: "file:///C:/icons/b.png" },
        { appId: "C", rawName: "C", iconUrl: "shell:AppsFolder\\C" },
        { appId: "D", rawName: "D", iconPng: "data:image/png;base64,AAAA" }
    ]);
    assert.equal(state.apps[0].iconUrl, "data:image/png;base64,iVBORw0KGgo=");
    assert.equal(state.apps[1].iconUrl, "file:///C:/icons/b.png");
    assert.equal(state.apps[2].iconUrl, "");
    assert.equal(state.apps[3].iconUrl, "data:image/png;base64,AAAA");
});

/* =====================================================================================
 * TaskbarModel: page building and bridge calls
 * =================================================================================== */

test("TaskbarModel: buildPage maps apps to the shell's item shape", () => {
    const page = Taskbar.buildPage(snapshot([
        { appId: "A", rawName: "微信 - 2 个运行窗口 已固定", displayName: "微信", isPinned: true, isRunning: true, windowCount: 2 },
        { appId: "B", rawName: "Notepad 已固定", displayName: "Notepad", isPinned: true, isRunning: false, windowCount: 0 },
        { appId: "C", rawName: "Terminal", displayName: "Terminal", isPinned: false, isRunning: false, windowCount: 0 }
    ]), { title: "Taskbar apps" });
    assert.equal(page.id, "taskbar");
    assert.equal(page.title, "Taskbar apps");
    assert.equal(page.items.length, 3);
    assert.deepEqual(page.items[0], {
        id: "A", label: "微信", icon: "", kind: "taskbar-app", subtitle: "运行中 · 2 个窗口", badge: "2"
    });
    assert.equal(page.items[1].subtitle, "已固定");
    assert.equal(page.items[2].subtitle, "");
    assert.equal(page.items[2].badge, "");
});

test("TaskbarModel: refresh without a bridge is an explicit empty error state", () => {
    const state = Taskbar.refresh(null);
    assert.equal(state.ok, false);
    assert.deepEqual(state.apps, []);
    assert.match(state.error, /尚未接入/);
    assert.equal(Taskbar.bridgeAvailable(null), false);
});

test("TaskbarModel: refresh prefers refreshTaskbarApps() and can read the taskbarApps property", () => {
    const json = snapshot([{ appId: "A", rawName: "微信" }]);
    const calls = [];
    const returning = {
        refreshTaskbarApps() { calls.push("refresh"); return json; },
        taskbarApps: snapshot([{ appId: "stale", rawName: "Stale" }])
    };
    const fromMethod = Taskbar.refresh(returning);
    assert.deepEqual(calls, ["refresh"]);
    assert.equal(fromMethod.apps[0].appId, "A");
    const propertyOnly = { taskbarApps: json, refreshTaskbarApps() { return undefined; } };
    assert.equal(Taskbar.refresh(propertyOnly).apps[0].appId, "A");
    // A bridge that updates its property and returns nothing is supported too.
    const asyncish = { taskbarApps: "", refreshTaskbarApps() { this.taskbarApps = json; } };
    assert.equal(Taskbar.refresh(asyncish).apps[0].appId, "A");
});

test("TaskbarModel: a throwing bridge or malformed reply surfaces an error, not stale fake rows", () => {
    const thrown = Taskbar.refresh({ refreshTaskbarApps() { throw new Error("COM exploded"); } });
    assert.equal(thrown.ok, false);
    assert.deepEqual(thrown.apps, []);
    assert.match(thrown.error, /COM exploded/);
    const bad = Taskbar.refresh({ refreshTaskbarApps() { return "not json"; } });
    assert.equal(bad.ok, false);
    assert.deepEqual(bad.apps, []);
});

test("TaskbarModel: activate calls the bridge with appId and display label", () => {
    const calls = [];
    const bridge = {
        activateTaskbarApp(appId, displayName) {
            calls.push([appId, displayName]);
            return JSON.stringify({ ok: true, outcome: "launched", message: "started", method: "AppsFolder" });
        }
    };
    const result = Taskbar.activate({ id: "A", label: "微信" }, bridge);
    assert.deepEqual(calls, [["A", "微信"]]);
    assert.deepEqual(result, { ok: true, outcome: "launched", message: "started", method: "AppsFolder" });
});

test("TaskbarModel: activation failures and missing bridges are reported without throwing", () => {
    const none = Taskbar.activate({ id: "A", label: "微信" }, null);
    assert.equal(none.ok, false);
    assert.match(none.message, /尚未接入/);
    const failed = Taskbar.activate({ id: "A", label: "微信" }, {
        activateTaskbarApp() { return JSON.stringify({ ok: false, outcome: "failed", message: "window-failed", method: "window-failed" }); }
    });
    assert.equal(failed.ok, false);
    assert.equal(failed.outcome, "failed");
    assert.equal(failed.message, "window-failed");
    const thrown = Taskbar.activate({ id: "A", label: "微信" }, {
        activateTaskbarApp() { throw new Error("no access"); }
    });
    assert.equal(thrown.ok, false);
    assert.match(thrown.message, /no access/);
    assert.equal(Taskbar.activate("", {}).ok, false);
});

test("TaskbarModel: activation accepts a void or plain-message bridge return", () => {
    assert.equal(Taskbar.normalizeActivation(undefined).ok, true);
    assert.equal(Taskbar.normalizeActivation("started").message, "started");
    assert.equal(Taskbar.normalizeActivation({ outcome: "failed" }).ok, false);
    const bridge = { activateTaskbarApp() { /* fire-and-forget QQ-style invokable */ } };
    assert.equal(Taskbar.activate("A", bridge).ok, true);
});

/* =====================================================================================
 * ShortcutStore: model, defaults, validation
 * =================================================================================== */

test("ShortcutStore: loads like QML, uses WheelCore limits, and exports the page contract", () => {
    assert.equal(Store.MAX_COUNT, 24);
    assert.equal(Store.MAX_COUNT, WheelCore.ConfigLimits.WHEEL_SHORTCUT_MAX_COUNT);
    assert.equal(Store.PAGE_ID, "shortcuts");
    assert.equal(Store.ITEM_KIND, "shortcut");
    assert.equal(Store.SCHEMA_VERSION, 1);
    assert.match(Store.DEFAULT_STORAGE_PATH, /wheel-shortcuts\.json$/);
});

test("ShortcutStore: defaults are QuickWheel's 8 entries in order, fresh on every call", () => {
    const a = Store.defaults();
    const b = Store.defaults();
    assert.equal(a.length, 8);
    assert.deepEqual(a.map((e) => e.name), ["此电脑", "回收站", "任务管理器", "控制面板", "设置", "终端", "PowerShell", "设备管理器"]);
    assert.deepEqual(a.map((e) => e.target), ["explorer.exe", "explorer.exe", "taskmgr.exe", "control.exe", "ms-settings:", "cmd.exe", "powershell.exe", "mmc.exe"]);
    assert.equal(a[0].arguments, "shell:MyComputerFolder");
    assert.equal(a[7].arguments, "%SystemRoot%\\System32\\devmgmt.msc");
    assert.notEqual(a, b);
    assert.notEqual(a[0], b[0]);
    assert.deepEqual(a, WheelCore.WheelShortcuts.createDefaults());
    a[0].name = "changed";
    assert.equal(b[0].name, "此电脑");
});

test("ShortcutStore: WheelCore validation is used (names, targets, lengths, max 24)", () => {
    assert.deepEqual(Store.validate(Store.defaults()), []);
    assert.ok(Store.validate([makeEntry({ name: "" })]).some((e) => /缺少名称/.test(e)));
    assert.ok(Store.validate([makeEntry({ target: "" })]).some((e) => /缺少启动目标/.test(e)));
    assert.ok(Store.validate([makeEntry({ name: "a".repeat(31) })]).some((e) => /名称不能超过 30/.test(e)));
    assert.ok(Store.validate([makeEntry({ target: "x".repeat(1025) })]).some((e) => /启动目标不能超过 1024/.test(e)));
    assert.ok(Store.validate([makeEntry({ arguments: "x".repeat(513) })]).some((e) => /参数不能超过 512/.test(e)));
    assert.ok(Store.validate([makeEntry({ iconPath: "x".repeat(1025) })]).some((e) => /图标路径不能超过 1024/.test(e)));
    const many = Array.from({ length: 25 }, (_, i) => makeEntry({ name: "Entry " + i }));
    assert.ok(Store.validate(many).some((e) => /最多 24/.test(e)));
    assert.ok(Store.validate(null).length > 0);
    assert.ok(Store.validate({}).length > 0);
});

/* =====================================================================================
 * ShortcutStore: JSON parse / serialize / injected storage
 * =================================================================================== */

test("ShortcutStore: absent JSON means first run and yields defaults", () => {
    for (const raw of [undefined, null, "", "   "]) {
        const state = Store.parse(raw);
        assert.equal(state.ok, true);
        assert.equal(state.missing, true);
        assert.equal(state.items.length, 8);
        assert.deepEqual(state.items, Store.defaults());
        assert.equal(state.dropped, 0);
    }
});

test("ShortcutStore: malformed JSON or malformed document reports an error and falls back to defaults", () => {
    const bad = Store.parse("{broken");
    assert.equal(bad.ok, false);
    assert.deepEqual(bad.items, Store.defaults());
    assert.match(bad.errors[0], /JSON/);
    assert.equal(Store.parse('{"schemaVersion":1}').ok, false);
    assert.equal(Store.parse('{"items":"nope"}').ok, false);
    assert.equal(Store.parse(42).ok, false);
    assert.equal(Store.parse('{"items":null}').ok, false);
});

test("ShortcutStore: an explicitly saved empty list stays empty (only missing means defaults)", () => {
    for (const raw of ['{"schemaVersion":1,"items":[]}', "[]"]) {
        const state = Store.parse(raw);
        assert.equal(state.ok, true);
        assert.equal(state.missing, false);
        assert.deepEqual(state.items, []);
    }
});

test("ShortcutStore: BOM, plain arrays and schemaVersion are accepted", () => {
    const raw = "\uFEFF" + JSON.stringify({ schemaVersion: 1, items: [makeEntry()] });
    const state = Store.parse(raw);
    assert.equal(state.ok, true);
    assert.equal(state.items.length, 1);
    assert.equal(state.schemaVersion, 1);
    assert.equal(Store.parse(JSON.stringify([makeEntry()])).items.length, 1);
});

test("ShortcutStore: load repairs/clips/drops like QuickWheel AppConfig.Sanitize and reports drops", () => {
    const raw = JSON.stringify({
        schemaVersion: 1,
        items: [
            { name: "", target: "  C:\\Tools\\Notepad.exe  ", arguments: "  ", iconPath: "  " },
            { name: "   ", target: "   " }, // dropped: no target
            null, // dropped
            { name: "x".repeat(40), target: "C:\\ok.exe", arguments: "a".repeat(600), iconPath: "i".repeat(1100) }
        ]
    });
    const state = Store.parse(raw);
    assert.equal(state.ok, true);
    assert.equal(state.items.length, 2);
    assert.equal(state.dropped, 2);
    assert.equal(state.items[0].name, "Notepad");
    assert.equal(state.items[0].target, "C:\\Tools\\Notepad.exe");
    assert.equal(state.items[1].name.length, 30);
    assert.equal(state.items[1].arguments.length, 512);
    assert.equal(state.items[1].iconPath.length, 1024);
    assert.equal(state.missing, false);
});

test("ShortcutStore: a hand-edited list longer than 24 is capped and extras are counted", () => {
    const items = Array.from({ length: 27 }, (_, i) => makeEntry({ name: "Entry " + i, target: "x" + i + ".exe" }));
    const state = Store.parse(JSON.stringify({ schemaVersion: 1, items }));
    assert.equal(state.ok, true);
    assert.equal(state.items.length, 24);
    assert.equal(state.dropped, 3);
    assert.equal(state.items[23].name, "Entry 23");
});

test("ShortcutStore: parse and sanitize do not mutate caller input", () => {
    const items = [makeEntry({ name: "  padded  " }), makeEntry({ target: "" })];
    const before = JSON.stringify(items);
    Store.parse(JSON.stringify({ items }));
    Store.sanitize(items);
    Store.commit(items);
    assert.equal(JSON.stringify(items), before);
});

test("ShortcutStore: serialize round-trips every field and is canonical JSON", () => {
    const items = Store.defaults();
    const text = Store.serialize(items);
    const parsed = JSON.parse(text);
    assert.equal(parsed.schemaVersion, 1);
    assert.deepEqual(parsed.items, items);
    assert.equal(text.includes("\n"), false);
    const back = Store.parse(text);
    assert.equal(back.ok, true);
    assert.equal(back.dropped, 0);
    assert.deepEqual(back.items, items);
    assert.equal(Store.equals(back.items, items), true);
});

test("ShortcutStore: loadFrom/saveTo use the injected JSON storage adapter only", () => {
    const disk = { text: "" };
    const storage = {
        read() { return disk.text || null; },
        write(text) { disk.text = text; }
    };
    const first = Store.loadFrom(storage);
    assert.equal(first.missing, true);
    assert.equal(first.items.length, 8);

    const edits = Store.defaults();
    edits[0].name = "This PC";
    const saved = Store.saveTo(storage, edits);
    assert.equal(saved.ok, true);
    assert.equal(typeof disk.text, "string");
    assert.equal(JSON.parse(disk.text).items[0].name, "This PC");

    const second = Store.loadFrom(storage);
    assert.equal(second.missing, false);
    assert.equal(second.items[0].name, "This PC");
    assert.equal(second.items.length, 8);
});

test("ShortcutStore: saveTo refuses invalid entries and never calls write", () => {
    let writes = 0;
    const storage = { write() { writes++; } };
    const bad = Store.saveTo(storage, [makeEntry({ target: "" })]);
    assert.equal(bad.ok, false);
    assert.ok(bad.errors.some((e) => /缺少启动目标/.test(e)));
    assert.equal(writes, 0);
});

test("ShortcutStore: save/load failures do not throw and keep the draft available", () => {
    const failing = { read() { throw new Error("disk offline"); }, write() { throw new Error("read-only"); } };
    const loaded = Store.loadFrom(failing);
    assert.equal(loaded.ok, false);
    assert.equal(loaded.items.length, 8);
    assert.match(loaded.errors[0], /disk offline/);
    const saved = Store.saveTo(failing, Store.defaults());
    assert.equal(saved.ok, false);
    assert.equal(saved.items.length, 8);
    assert.match(saved.errors[0], /read-only/);
    const noAdapter = Store.saveTo(null, Store.defaults());
    assert.equal(noAdapter.ok, false);
    assert.match(noAdapter.errors[0], /没有可用/);
});

test("ShortcutStore: loadFrom without an adapter shows defaults with an unsaved warning", () => {
    const state = Store.loadFrom(null);
    assert.equal(state.ok, false);
    assert.equal(state.items.length, 8);
    assert.match(state.errors[0], /没有可用/);
});

/* =====================================================================================
 * ShortcutStore: add, remove, reorder, update, reset — all immutable
 * =================================================================================== */

test("ShortcutStore: add appends a placeholder draft and reports its index", () => {
    const start = [makeEntry()];
    const added = Store.add(start);
    assert.equal(added.ok, true);
    assert.equal(added.index, 1);
    assert.equal(added.items.length, 2);
    assert.deepEqual(added.items[1], { name: "新快捷方式", target: "", arguments: "", iconPath: "" });
    assert.equal(start.length, 1, "input list must not be mutated");
    // The placeholder is a draft: strict validation blocks saving it.
    assert.ok(Store.validate(added.items).some((e) => /缺少启动目标/.test(e)));
});

test("ShortcutStore: add takes the four supplied fields and refuses a 25th entry", () => {
    const one = Store.add([], makeEntry({ name: "X" }));
    assert.deepEqual(one.items[0], { name: "X", target: "notepad.exe", arguments: "", iconPath: "" });
    const full = Array.from({ length: 24 }, (_, i) => makeEntry({ name: "E" + i }));
    const refused = Store.add(full, makeEntry());
    assert.equal(refused.ok, false);
    assert.equal(refused.items.length, 24);
    assert.match(refused.error, /24/);
});

test("ShortcutStore: remove removes only the index and picks a sensible next selection", () => {
    const items = [makeEntry({ name: "A" }), makeEntry({ name: "B" }), makeEntry({ name: "C" })];
    const middle = Store.remove(items, 1);
    assert.equal(middle.ok, true);
    assert.deepEqual(middle.items.map((e) => e.name), ["A", "C"]);
    assert.equal(middle.index, 1);
    assert.equal(items.length, 3);
    const last = Store.remove(items, 2);
    assert.equal(last.index, 1);
    assert.equal(Store.remove([], 0).ok, false);
    assert.equal(Store.remove(items, -1).ok, false);
    assert.equal(Store.remove(items, 3).ok, false);
    assert.equal(Store.remove(items, 1.5).ok, false);
    assert.equal(Store.remove(items, "1").ok, false);
});

test("ShortcutStore: move/moveUp/moveDown reorder immutably and keep all entries", () => {
    const items = [makeEntry({ name: "A" }), makeEntry({ name: "B" }), makeEntry({ name: "C" })];
    const moved = Store.move(items, 2, 0);
    assert.equal(moved.ok, true);
    assert.deepEqual(moved.items.map((e) => e.name), ["C", "A", "B"]);
    assert.equal(items[0].name, "A");
    const up = Store.moveUp(items, 1);
    assert.deepEqual(up.items.map((e) => e.name), ["B", "A", "C"]);
    assert.equal(up.index, 0);
    const down = Store.moveDown(items, 1);
    assert.deepEqual(down.items.map((e) => e.name), ["A", "C", "B"]);
    assert.equal(down.index, 2);
    assert.equal(Store.moveUp(items, 0).ok, false);
    assert.equal(Store.moveDown(items, 2).ok, false);
    assert.equal(Store.move(items, 0, 9).ok, false);
    assert.equal(Store.move(items, 0, 0).ok, true);
    assert.deepEqual(Store.move(items, 0, 0).items, items);
    assert.equal(Store.moveUp([], 0).ok, false);
});

test("ShortcutStore: update edits only the four model fields and preserves draft whitespace", () => {
    const items = [makeEntry(), makeEntry({ name: "Second" })];
    const updated = Store.update(items, 0, { name: "  记事本  ", target: "notepad.exe", extra: "ignored" });
    assert.equal(updated.ok, true);
    assert.equal(updated.items[0].name, "  记事本  ");
    assert.equal(updated.items[0].target, "notepad.exe");
    assert.equal(Object.prototype.hasOwnProperty.call(updated.items[0], "extra"), false);
    assert.equal(items[0].name, "记事本");
    assert.equal(updated.items[1].name, "Second");
    assert.equal(Store.update(items, 0, { arguments: undefined }).items[0].arguments, "");
    assert.equal(Store.update(items, 9, { name: "x" }).ok, false);
    assert.equal(Store.update(items, 0, null).ok, false);
});

test("ShortcutStore: commit validates strictly, trims, and returns copies", () => {
    const good = [makeEntry({ name: "  记事本  ", target: "  notepad.exe  " })];
    const committed = Store.commit(good);
    assert.equal(committed.ok, true);
    assert.deepEqual(committed.items[0], { name: "记事本", target: "notepad.exe", arguments: "", iconPath: "" });
    assert.equal(good[0].name, "  记事本  ");
    assert.equal(committed.dropped, 0);

    const bad = [makeEntry({ target: "" })];
    const refused = Store.commit(bad);
    assert.equal(refused.ok, false);
    assert.ok(refused.errors.some((e) => /缺少启动目标/.test(e)));
    assert.deepEqual(refused.items, bad);
    assert.notEqual(refused.items, bad);
});

test("ShortcutStore: reset gives fresh defaults and equals compares with WheelCore", () => {
    const reset = Store.reset();
    assert.equal(reset.length, 8);
    reset[2].name = "changed";
    assert.equal(Store.defaults()[2].name, "任务管理器");
    assert.equal(Store.equals(Store.defaults(), WheelCore.WheelShortcuts.createDefaults()), true);
    assert.equal(Store.equals(Store.defaults(), []), false);
});

/* =====================================================================================
 * ShortcutStore: icon resolution and the shortcuts page
 * =================================================================================== */

test("ShortcutStore: environment expansion is case-insensitive and leaves unknown values", () => {
    const env = { SystemRoot: "D:\\Windows", localappdata: "D:\\Users\\me\\AppData\\Local" };
    assert.equal(Store.expandEnv("%SystemRoot%\\System32\\cmd.exe", env), "D:\\Windows\\System32\\cmd.exe");
    assert.equal(Store.expandEnv("%LOCALAPPDATA%\\x.png", env), "D:\\Users\\me\\AppData\\Local\\x.png");
    assert.equal(Store.expandEnv("%NOPE%\\x", env), "%NOPE%\\x");
    assert.equal(Store.expandEnv("%SystemRoot%\\x"), "%SystemRoot%\\x");
});

test("ShortcutStore: icon candidates are iconPath then target, expanded and case-insensitively deduplicated", () => {
    const env = { SystemRoot: "C:\\Windows" };
    assert.deepEqual(
        Store.iconCandidates(makeEntry({ iconPath: "%SystemRoot%\\System32\\Taskmgr.exe", target: "taskmgr.exe" }), env),
        ["C:\\Windows\\System32\\Taskmgr.exe", "taskmgr.exe"]);
    assert.deepEqual(
        Store.iconCandidates(makeEntry({ iconPath: "", target: "taskmgr.exe" }), env),
        ["taskmgr.exe", "C:\\Windows\\System32\\taskmgr.exe"]);
    assert.deepEqual(
        Store.iconCandidates(makeEntry({ iconPath: "C:\\A.png", target: "c:\\a.PNG" }), env),
        ["C:\\A.png"]);
    assert.deepEqual(Store.iconCandidates(makeEntry({ iconPath: "", target: "" }), env), []);
    assert.deepEqual(Store.iconCandidates(null, env), []);
});

test("ShortcutStore: icon source classification separates direct URLs, images, shell extraction and other URIs", () => {
    assert.equal(Store.classifyIconSource("data:image/png;base64,AAAA"), "direct");
    assert.equal(Store.classifyIconSource("qrc:/icons/x.png"), "direct");
    assert.equal(Store.classifyIconSource("https://example.test/icon.png"), "direct");
    assert.equal(Store.classifyIconSource("C:\\Icons\\a.PNG"), "image");
    assert.equal(Store.classifyIconSource("file:///C:/Icons/a.ico"), "image");
    assert.equal(Store.classifyIconSource("C:\\Program Files\\App\\app.exe"), "shell");
    assert.equal(Store.classifyIconSource("shell:AppsFolder\\A"), "shell");
    assert.equal(Store.classifyIconSource("taskmgr.exe"), "shell");
    assert.equal(Store.classifyIconSource("%SystemRoot%\\System32\\cmd.exe"), "shell");
    assert.equal(Store.classifyIconSource("ms-settings:"), "other");
    assert.equal(Store.classifyIconSource(""), "other");
});

test("ShortcutStore: Windows/UNC paths become encoded file URLs and existing URLs pass through", () => {
    assert.equal(Store.toFileUrl("C:\\Program Files\\App\\icon.png"), "file:///C:/Program%20Files/App/icon.png");
    assert.equal(Store.toFileUrl("D:/Pictures/猫 图标.svg"), "file:///D:/Pictures/%E7%8C%AB%20%E5%9B%BE%E6%A0%87.svg");
    assert.equal(Store.toFileUrl("\\\\server\\share\\My Icon.png"), "file://server/share/My%20Icon.png");
    assert.equal(Store.toFileUrl("file:///C:/already.png"), "file:///C:/already.png");
    assert.equal(Store.toFileUrl("data:image/png;base64,AAAA"), "data:image/png;base64,AAAA");
    assert.equal(Store.toFileUrl("https://example.test/a b.png"), "https://example.test/a b.png");
    assert.equal(Store.toFileUrl("C:\\a\\it's(1).png"), "file:///C:/a/it%27s%281%29.png");
});

test("ShortcutStore: iconFor uses local image files directly and asks the bridge for shell icons", () => {
    const image = makeEntry({ iconPath: "C:\\Icons\\My App.png", target: "C:\\App\\a.exe" });
    assert.equal(Store.iconFor(image), "file:///C:/Icons/My%20App.png");

    const exe = makeEntry({ iconPath: "", target: "C:\\Windows\\System32\\notepad.exe" });
    assert.equal(Store.iconFor(exe), "");
    const requested = [];
    const resolved = Store.iconFor(exe, (source) => {
        requested.push(source);
        return "data:image/png;base64,AAAA";
    });
    assert.equal(resolved, "data:image/png;base64,AAAA");
    assert.deepEqual(requested, ["C:\\Windows\\System32\\notepad.exe"]);
    // A resolver that throws or returns nothing is harmless.
    assert.equal(Store.iconFor(exe, () => { throw new Error("no icon"); }), "");
    assert.equal(Store.iconFor(exe, () => ""), "");
});

test("ShortcutStore: buildPage emits shortcuts items with label fallback, target subtitle and resolved icons", () => {
    const items = [
        makeEntry({ name: "记事本", target: "notepad.exe" }),
        makeEntry({ name: "   ", target: "https://example.test", iconPath: "C:\\Icons\\web.png" }),
        makeEntry({ name: "Settings", target: "ms-settings:", iconPath: "%SystemRoot%\\SystemSettings.exe" })
    ];
    const page = Store.buildPage(items, {
        title: "System shortcuts",
        env: { SystemRoot: "C:\\Windows" },
        resolveIcon(source) { return source === "C:\\Windows\\SystemSettings.exe" ? "data:image/png;base64,BBBB" : ""; }
    });
    assert.equal(page.id, "shortcuts");
    assert.equal(page.title, "System shortcuts");
    assert.equal(page.kind, undefined);
    assert.equal(page.items.length, 3);
    assert.deepEqual(page.items[0], { id: "shortcut-0", label: "记事本", icon: "", kind: "shortcut", subtitle: "notepad.exe" });
    assert.equal(page.items[1].label, "快捷方式");
    assert.equal(page.items[1].icon, "file:///C:/Icons/web.png");
    assert.equal(page.items[2].icon, "data:image/png;base64,BBBB");
    assert.equal(page.items[2].subtitle, "ms-settings:");
    assert.equal(page.empty, false);
    assert.equal(items[0].name, "记事本");
});

test("ShortcutStore: buildPage handles null/empty lists and skips null entries", () => {
    assert.deepEqual(Store.buildPage(null).items, []);
    assert.equal(Store.buildPage(null).empty, true);
    assert.equal(Store.buildPage([]).id, "shortcuts");
    assert.equal(Store.buildPage([null, undefined]).items.length, 0);
    assert.equal(Store.buildPage([makeEntry()]).title, "系统快捷方式");
    assert.equal(Store.buildPage, Store.shortcutsPage);
});

test("ShortcutStore: initials never throw on an empty or non-Latin name", () => {
    assert.equal(Store.initials("File Explorer"), "FI");
    assert.equal(Store.initials("记事本"), "记事");
    assert.equal(Store.initials(""), "?");
    assert.equal(Store.initials(null), "?");
});

test("ShortcutStore: wheel item ids resolve to entries and launch passes trimmed fields to the bridge", () => {
    const items = [makeEntry({ name: " 记事本 ", target: " notepad.exe ", arguments: " file.txt " })];
    assert.equal(Store.itemId(0), "shortcut-0");
    assert.equal(Store.indexOfItemId("shortcut-0"), 0);
    assert.equal(Store.indexOfItemId(2), 2);
    assert.equal(Store.indexOfItemId("shortcut-"), -1);
    assert.equal(Store.indexOfItemId("shortcut-0x"), -1);
    assert.equal(Store.indexOfItemId(-1), -1);
    assert.equal(Store.indexOfItemId(1.5), -1);
    assert.equal(Store.entryAt(items, "shortcut-0"), items[0]);
    assert.equal(Store.entryAt(items, 9), null);
    assert.equal(Store.entryAt(null, "shortcut-0"), null);

    const calls = [];
    const bridge = {
        launchWheelShortcut(name, target, args) {
            calls.push([name, target, args]);
            return JSON.stringify({ ok: true, outcome: "launched", message: "已启动「记事本」", method: "shortcut" });
        }
    };
    const result = Store.launch("shortcut-0", items, bridge);
    assert.deepEqual(calls, [["记事本", "notepad.exe", "file.txt"]]);
    assert.equal(result.ok, true);
    assert.equal(result.outcome, "launched");
    assert.equal(result.method, "shortcut");
    // Numeric index works too (for owners that already know the selected row).
    Store.launchByIndex(0, items, bridge);
    assert.equal(calls.length, 2);
});

test("ShortcutStore: shortcut launch reports missing bridge/entry/bad result without throwing", () => {
    const items = [makeEntry()];
    assert.equal(Store.launch("shortcut-0", items, null).ok, false);
    assert.match(Store.launch("shortcut-0", items, null).message, /尚未接入/);
    assert.equal(Store.launch("shortcut-9", items, {}).ok, false);
    assert.equal(Store.launch("bogus", items, {}).ok, false);
    const failed = Store.launch("shortcut-0", items, {
        launchWheelShortcut() { return JSON.stringify({ ok: false, outcome: "failed", message: "missing target" }); }
    });
    assert.equal(failed.ok, false);
    assert.equal(failed.message, "missing target");
    const thrown = Store.launch("shortcut-0", items, {
        launchWheelShortcut() { throw new Error("shell error"); }
    });
    assert.equal(thrown.ok, false);
    assert.match(thrown.message, /shell error/);
    assert.equal(Store.normalizeLaunch(undefined).ok, true);
    assert.equal(Store.normalizeLaunch({ outcome: "failed" }).ok, false);
});
