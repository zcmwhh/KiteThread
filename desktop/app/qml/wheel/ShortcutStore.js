.import "WheelCore.js" as WheelCore

/*
 * ShortcutStore.js - configuration for the wheel's "system shortcuts" page.
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * The entry model, defaults, limits, sanitising and validation rules are
 * QuickWheel (MIT, see LICENSES/MIT-QuickWheel.txt) and live in
 * WheelCore.js/WheelShortcuts. This file only adds the wheel page's settings
 * operations: JSON load/save through an injected storage object, drafts,
 * add/remove/move/edit, and icon candidates.
 *
 * This is a traditional QML script. In QML use:
 *
 *   import "ShortcutStore.js" as ShortcutStore
 *   var state = ShortcutStore.loadFrom(storage)   // storage: {read(), write(text)}
 *   var page  = ShortcutStore.buildPage(state.items, { resolveIcon: fn, env: {...} })
 *
 * Storage is NOT opened by this library. The lead owns the path; the suggested
 * one is DEFAULT_STORAGE_PATH below. No QuickWheel autostart/elevation setting
 * is read or written. JSON shape: { "schemaVersion": 1, "items": [ ... ] }.
 *
 * Shortcut object: { name, target, arguments, iconPath } (all strings).
 * Page contract (lead-confirmed): { id: "shortcuts", title: "系统快捷方式",
 * items: [{ id: "shortcut-0", label, icon, kind: "shortcut", subtitle }] }.
 */

var MAX_COUNT = WheelCore.ConfigLimits.WHEEL_SHORTCUT_MAX_COUNT;
var SCHEMA_VERSION = 1;
var PAGE_ID = "shortcuts";
var TITLE = "系统快捷方式";
var ITEM_KIND = "shortcut";
var FALLBACK_NAME = "快捷方式";
var ADDED_NAME = "新快捷方式";
/**
 * Suggested location only. The bridge/storage adapter decides where it really
 * lives; e.g. %LOCALAPPDATA%\Nectarlink\wheel-shortcuts.json.
 */
var DEFAULT_STORAGE_PATH = "%LOCALAPPDATA%\\Nectarlink\\wheel-shortcuts.json";
var STORAGE_FIELDS = ["name", "target", "arguments", "iconPath"];

function str(value) {
    return value == null ? "" : String(value);
}

function cloneEntry(entry) {
    return WheelCore.WheelShortcuts.cloneEntry(entry);
}

function clone(items) {
    return WheelCore.WheelShortcuts.cloneList(items);
}

function isEmptyObject(value) {
    return value == null || typeof value !== "object";
}

function isIndex(items, index) {
    return typeof index === "number" && index >= 0 && index < items.length && Math.floor(index) === index;
}

/** New default entries (the same 8 as QuickWheel, already cloned). */
function defaults() {
    return WheelCore.WheelShortcuts.createDefaults();
}

function deriveName(target) {
    return WheelCore.WheelShortcuts.deriveName(str(target));
}

/** Strict validation messages from WheelCore (name required, max lengths, max 24). */
function validate(items) {
    if (!Array.isArray(items)) return ["系统快捷方式列表格式无效。"];
    return WheelCore.WheelShortcuts.validateList(items);
}

/**
 * Sanitises a hand-edited list the way QuickWheel's AppConfig.Sanitize did:
 * trim/clip fields, derive an empty name from the target, drop entries with no
 * target, cap at 24. The input is not mutated. Use validate() first if the
 * user must see an error instead of silently repaired values.
 */
function sanitize(items) {
    var clean = [];
    if (!Array.isArray(items)) return clean;
    for (var i = 0; i < items.length && clean.length < MAX_COUNT; i++) {
        var entry = WheelCore.WheelShortcuts.sanitizeEntry(items[i]);
        if (entry !== null) clean.push(entry);
    }
    return clean;
}

/**
 * Parses persisted JSON (or an array, for callers with data already decoded).
 * A missing value means "first run": the 8 defaults, missing=true.
 * A present but malformed document falls back to defaults with ok=false and an
 * error; it never throws. Sanitisation repairs valid-but-messy entries and
 * reports how many entries were dropped in `dropped`.
 *
 * Returns { ok, items, errors, dropped, missing, schemaVersion }.
 */
function parse(raw) {
    var missing = raw === undefined || raw === null || (typeof raw === "string" && raw.replace(/^\uFEFF/, "").trim() === "");
    if (missing) {
        return { ok: true, items: defaults(), errors: [], dropped: 0, missing: true, schemaVersion: SCHEMA_VERSION };
    }

    var parsed = raw;
    if (typeof raw === "string") {
        try {
            parsed = JSON.parse(raw.replace(/^\uFEFF/, "").trim());
        } catch (error) {
            return {
                ok: false, items: defaults(), errors: ["系统快捷方式配置不是有效 JSON：" + str(error.message || error)],
                dropped: 0, missing: false, schemaVersion: 0
            };
        }
    }

    var sourceItems;
    var schemaVersion = SCHEMA_VERSION;
    if (Array.isArray(parsed)) {
        sourceItems = parsed;
    } else if (parsed && typeof parsed === "object" && Array.isArray(parsed.items)) {
        sourceItems = parsed.items;
        if (typeof parsed.schemaVersion === "number") schemaVersion = parsed.schemaVersion;
    } else {
        return {
            ok: false, items: defaults(), errors: ["系统快捷方式配置格式无效：缺少 items 列表。"],
            dropped: 0, missing: false, schemaVersion: 0
        };
    }

    var clean = [];
    var dropped = 0;
    for (var i = 0; i < sourceItems.length; i++) {
        var entry = WheelCore.WheelShortcuts.sanitizeEntry(sourceItems[i]);
        if (entry === null || clean.length >= MAX_COUNT) {
            dropped++;
            continue;
        }
        clean.push(entry);
    }
    return {
        ok: true, items: clean, errors: [], dropped: dropped, missing: false,
        schemaVersion: schemaVersion
    };
}

/** Canonical persisted JSON. The input is not mutated. */
function serialize(items) {
    return JSON.stringify({ schemaVersion: SCHEMA_VERSION, items: clone(items) });
}

/**
 * Loads through an injected storage adapter: { read() -> JSON string|null }.
 * No adapter means defaults with ok=false and an explanatory error, so a
 * caller can still show the page.
 */
function loadFrom(storage) {
    if (!storage || typeof storage.read !== "function") {
        var noStorage = parse(undefined);
        noStorage.ok = false;
        noStorage.errors = ["没有可用的系统快捷方式存储。已显示默认项，修改尚未保存。"];
        return noStorage;
    }
    try {
        return parse(storage.read());
    } catch (error) {
        var failed = parse(undefined);
        failed.ok = false;
        failed.errors = ["读取系统快捷方式失败：" + str(error.message || error)];
        return failed;
    }
}

/**
 * Validates, sanitises and writes through the injected adapter
 * { write(text) }. Invalid entries are not persisted. Returns
 * { ok, items, errors, text }.
 */
function saveTo(storage, items) {
    var errors = validate(items);
    if (errors.length > 0) {
        return { ok: false, items: Array.isArray(items) ? clone(items) : [], errors: errors, text: "" };
    }
    var clean = sanitize(items);
    var text = serialize(clean);
    if (!storage || typeof storage.write !== "function") {
        return { ok: false, items: clean, errors: ["没有可用的系统快捷方式存储，未保存。"], text: "" };
    }
    try {
        storage.write(text);
    } catch (error) {
        return { ok: false, items: clean, errors: ["保存系统快捷方式失败：" + str(error.message || error)], text: "" };
    }
    return { ok: true, items: clean, errors: [], text: text };
}

/**
 * The editor's "OK" step: validate the draft strictly; only when it is valid
 * return trimmed/sanitised entries ready for serialize/saveTo.
 */
function commit(items) {
    var errors = validate(items);
    if (errors.length > 0) {
        return { ok: false, items: Array.isArray(items) ? clone(items) : [], errors: errors, dropped: 0 };
    }
    var clean = sanitize(items);
    return {
        ok: true, items: clean, errors: [],
        dropped: Math.max(0, items.length - clean.length)
    };
}

/**
 * Appends a draft. `entry` may supply fields; omitted fields use QuickWheel's
 * editor placeholder. A draft may have an empty target until the user fills
 * it; commit/validate reject that. Returns { ok, items, index, error }.
 */
function add(items, entry) {
    var current = clone(items);
    if (current.length >= MAX_COUNT) {
        return { ok: false, items: current, index: -1, error: "最多只能添加 " + MAX_COUNT + " 个系统快捷方式。" };
    }
    var source = entry && typeof entry === "object" ? entry : {};
    var draft = {
        name: source.name !== undefined ? str(source.name) : ADDED_NAME,
        target: str(source.target),
        arguments: str(source.arguments),
        iconPath: str(source.iconPath)
    };
    if (draft.name.trim() === "") draft.name = ADDED_NAME;
    current.push(draft);
    return { ok: true, items: current, index: current.length - 1, error: "" };
}

function remove(items, index) {
    var current = clone(items);
    if (!isIndex(current, index)) {
        return { ok: false, items: current, index: -1, error: "没有可删除的系统快捷方式。" };
    }
    current.splice(index, 1);
    return { ok: true, items: current, index: Math.min(index, current.length - 1), error: "" };
}

/** Moves the entry to `to` (0-based, inclusive), preserving all others. */
function move(items, from, to) {
    var current = clone(items);
    if (!isIndex(current, from) || !isIndex(current, to)) {
        return { ok: false, items: current, index: from, error: "无法移动：位置超出范围。" };
    }
    if (from === to) return { ok: true, items: current, index: to, error: "" };
    var moved = current.splice(from, 1)[0];
    current.splice(to, 0, moved);
    return { ok: true, items: current, index: to, error: "" };
}

function moveUp(items, index) {
    var current = clone(items);
    if (!isIndex(current, index)) {
        return { ok: false, items: current, index: index, error: "无法移动：位置超出范围。" };
    }
    if (index === 0) return { ok: false, items: current, index: index, error: "已经在最前面。" };
    return move(current, index, index - 1);
}

function moveDown(items, index) {
    var current = clone(items);
    if (!isIndex(current, index)) {
        return { ok: false, items: current, index: index, error: "无法移动：位置超出范围。" };
    }
    if (index === current.length - 1) return { ok: false, items: current, index: index, error: "已经在最后面。" };
    return move(current, index, index + 1);
}

/**
 * Edits fields of one entry as the user types. Only the four model fields are
 * copied; values are not trimmed here (commit()/saveTo() trim and validate).
 */
function update(items, index, patch) {
    var current = clone(items);
    if (!isIndex(current, index)) {
        return { ok: false, items: current, index: index, error: "无法修改：位置超出范围。" };
    }
    if (isEmptyObject(patch)) {
        return { ok: false, items: current, index: index, error: "没有要修改的字段。" };
    }
    for (var i = 0; i < STORAGE_FIELDS.length; i++) {
        var field = STORAGE_FIELDS[i];
        if (Object.prototype.hasOwnProperty.call(patch, field)) {
            current[index][field] = str(patch[field]);
        }
    }
    return { ok: true, items: current, index: index, error: "" };
}

/** Restores the 8 QuickWheel defaults (not written until saveTo). */
function reset() {
    return defaults();
}

function equals(left, right) {
    return WheelCore.WheelShortcuts.listsEqual(left, right);
}

/* ---------------------------------------------------------------------------------------
 * Icons (resolution of names, not rasterisation)
 * ------------------------------------------------------------------------------------- */

var IMAGE_EXTENSION = /\.(?:png|jpe?g|webp|gif|bmp|svg|ico)$/i;
var DIRECT_URL = /^(?:data:image\/|image:\/\/|qrc:|https?:\/\/)/i;
var ANY_SCHEME = /^[a-zA-Z][a-zA-Z0-9+.-]*:/;

/**
 * Expands %NAME% using the supplied map, case-insensitively (Windows env var
 * names are). Unknown placeholders stay verbatim, like Windows does. This
 * library cannot read the process environment itself; a resolver may pass
 * { SystemRoot: "D:\\Windows", ... }, and Rust's launch helper expands the rest.
 */
function expandEnv(value, variables) {
    var text = str(value);
    if (!variables) return text;
    return text.replace(/%([^%]+)%/g, function (all, name) {
        var lower = name.toLowerCase();
        for (var key in variables) {
            if (Object.prototype.hasOwnProperty.call(variables, key) && key.toLowerCase() === lower) {
                return str(variables[key]);
            }
        }
        return all;
    });
}

/**
 * Icon sources in the order QuickWheel tried them: the explicit icon path,
 * then the launch target. Expanded with `variables` when supplied, trimmed
 * and de-duplicated case-insensitively (Windows paths). A bare "foo.exe" also
 * gets %SystemRoot%\System32\foo.exe when SystemRoot is known.
 */
function iconCandidates(entry, variables) {
    if (!entry || typeof entry !== "object") return [];
    var candidates = [];
    var seen = {};
    function push(value) {
        var text = str(value).trim();
        if (!text) return;
        var key = text.toLowerCase();
        if (seen[key]) return;
        seen[key] = true;
        candidates.push(text);
    }
    push(expandEnv(entry.iconPath, variables));
    var target = expandEnv(entry.target, variables);
    push(target);
    if (/^[^\\/]+\.exe$/i.test(target)) {
        var root = "";
        if (variables) {
            for (var key in variables) {
                if (Object.prototype.hasOwnProperty.call(variables, key) && key.toLowerCase() === "systemroot")
                    root = str(variables[key]);
            }
        }
        if (root) push(root.replace(/[\\/]+$/, "") + "\\System32\\" + target);
    }
    return candidates;
}

/**
 * "direct": QML Image can load it as-is (data:image, image://, qrc:, http[s]).
 * "image": a filesystem image path; wrap with toFileUrl.
 * "shell": needs Windows shell icon extraction (shell: name, .exe/.dll/.lnk,
 *          or an env placeholder a bridge must expand).
 * "other": a URI target that is not an image (no icon candidate).
 */
function classifyIconSource(source) {
    var text = str(source).trim();
    if (!text) return "other";
    if (DIRECT_URL.test(text)) return "direct";
    if (/^file:\/\//i.test(text)) return IMAGE_EXTENSION.test(text) ? "image" : "shell";
    if (ANY_SCHEME.test(text) && !/^[a-zA-Z]:[\\/]/.test(text)) {
        // shell:..., ms-settings:, https:... (https was handled above).
        if (/^shell:/i.test(text)) return "shell";
        return "other";
    }
    if (IMAGE_EXTENSION.test(text)) return "image";
    return "shell";
}

function encodeFileSegment(segment) {
    return encodeURIComponent(segment).replace(/[!'()*]/g, function (c) {
        return "%" + c.charCodeAt(0).toString(16).toUpperCase();
    });
}

/**
 * Converts a Windows (or absolute POSIX) filesystem path to a QML Image-safe
 * file URL, leaving an existing URL alone. UNC paths become file://server/…,
 * drive paths file:///C:/…, and each path segment is percent-encoded.
 */
function toFileUrl(value) {
    var text = str(value).trim();
    if (!text) return "";
    if (/^(?:data:|image:\/\/|qrc:|file:|https?:)/i.test(text)) return text;
    var path = text.replace(/\\/g, "/");
    if (path.indexOf("//") === 0) {
        var pieces = path.slice(2).split("/");
        var host = pieces.shift();
        return "file://" + host + (pieces.length ? "/" + pieces.map(encodeFileSegment).join("/") : "");
    }
    if (/^[A-Za-z]:\//.test(path)) {
        var drive = path.slice(0, 2);
        var rest = path.slice(3).split("/");
        return "file:///" + drive + (rest.length ? "/" + rest.map(encodeFileSegment).join("/") : "/");
    }
    if (path.charAt(0) === "/") {
        return "file://" + path.split("/").map(encodeFileSegment).join("/");
    }
    return path.split("/").map(encodeFileSegment).join("/");
}

/**
 * Resolves one icon URL. `resolveIcon(source)` is optional and asks a bridge to
 * extract a shell icon as a data:/file: URL (win/taskbar_apps.rs currently does
 * not implement this, so without one the shell's own fallback glyph is used).
 * Direct image paths work without any bridge. Never throws.
 */
function iconFor(entry, resolveIcon, variables) {
    var candidates = iconCandidates(entry, variables);
    for (var i = 0; i < candidates.length; i++) {
        var source = candidates[i];
        var kind = classifyIconSource(source);
        if (kind === "direct") return source;
        if (kind === "image") return toFileUrl(source);
        if (typeof resolveIcon === "function") {
            try {
                var resolved = resolveIcon(source);
                if (resolved) return str(resolved);
            } catch (error) {
                // A missing icon must not stop the page from being built.
            }
        }
    }
    return "";
}

function initials(name) {
    var text = str(name).trim();
    if (!text) return "?";
    var letters = [];
    for (var i = 0; i < text.length; i++) {
        var ch = text.charAt(i);
        if (/[A-Za-z0-9\u00C0-\uFFFF]/.test(ch)) letters.push(ch);
        if (letters.length >= 2) break;
    }
    return letters.length ? letters.join("").toUpperCase() : "?";
}

/**
 * Builds the wheel's "shortcuts" page from configured entries. options:
 *   title, resolveIcon(source), env({SystemRoot,...})
 * The persisted list is not modified. Empty-name labels fall back to
 * "快捷方式", matching QuickWheel's WheelItemFactory.
 */
function buildPage(items, options) {
    var opts = options || {};
    var list = Array.isArray(items) ? items : [];
    var pageItems = [];
    for (var i = 0; i < list.length; i++) {
        var entry = list[i];
        if (!entry || typeof entry !== "object") continue;
        var label = str(entry.name).trim() || FALLBACK_NAME;
        var target = str(entry.target).trim();
        pageItems.push({
            id: "shortcut-" + i,
            label: label,
            icon: iconFor(entry, opts.resolveIcon, opts.env),
            kind: ITEM_KIND,
            subtitle: target
        });
    }
    return {
        id: PAGE_ID,
        title: opts.title || TITLE,
        items: pageItems,
        empty: pageItems.length === 0,
        // Optional per-page copy QuickWheelWindow.qml already understands.
        emptyTitle: opts.emptyTitle || "还没有系统快捷方式",
        emptyHint: opts.emptyHint || "在轮盘设置里添加系统快捷方式"
    };
}

var shortcutsPage = buildPage;

/** The stable-enough item id buildPage() gives the entry at `index`. */
function itemId(index) {
    return "shortcut-" + index;
}

/**
 * Maps a wheel item id ("shortcut-3", as emitted by QuickWheelWindow's
 * itemActivated) or a numeric index to its position. Returns -1 when invalid.
 */
function indexOfItemId(itemIdOrIndex) {
    if (typeof itemIdOrIndex === "number")
        return Math.floor(itemIdOrIndex) === itemIdOrIndex && itemIdOrIndex >= 0 ? itemIdOrIndex : -1;
    var match = /^shortcut-(\d+)$/.exec(str(itemIdOrIndex));
    return match ? parseInt(match[1], 10) : -1;
}

/** The configured entry a wheel item id points at, or null. */
function entryAt(items, itemIdOrIndex) {
    if (!Array.isArray(items)) return null;
    var index = indexOfItemId(itemIdOrIndex);
    return index >= 0 && index < items.length && items[index] && typeof items[index] === "object"
        ? items[index] : null;
}

function normalizeLaunch(result) {
    if (result === undefined || result === null || result === "") {
        return { ok: true, outcome: "ok", message: "", method: "shortcut" };
    }
    if (typeof result === "string") {
        var parsed;
        try { parsed = JSON.parse(result); } catch (error) {
            return { ok: true, outcome: "ok", message: result, method: "shortcut" };
        }
        if (parsed && typeof parsed === "object") return normalizeLaunch(parsed);
        return { ok: true, outcome: "ok", message: result, method: "shortcut" };
    }
    if (typeof result !== "object") {
        return { ok: true, outcome: "ok", message: String(result), method: "shortcut" };
    }
    var outcome = str(result.outcome) || (result.ok === false ? "failed" : "ok");
    var message = str(result.message);
    var ok = result.ok !== undefined
        ? (result.ok === true || result.ok === 1 || result.ok === "1" || String(result.ok).toLowerCase() === "true")
        : outcome !== "failed";
    return { ok: ok, outcome: outcome, message: message, method: str(result.method) || "shortcut" };
}

/**
 * Launches the shortcut for an activated wheel item. The bridge must expose
 *   launchWheelShortcut(name, target, arguments) -> Launch JSON or void
 * which the lead wires to win/taskbar_apps.rs::launch_shortcut_json (run off the
 * Qt GUI thread). `%VAR%` expansion and the protocol-URI fallback happen in
 * Rust. Returns { ok, outcome, message, method }.
 */
function launch(itemIdOrIndex, items, bridge) {
    var entry = entryAt(items, itemIdOrIndex);
    if (!entry) {
        return { ok: false, outcome: "failed", message: "找不到系统快捷方式。", method: "shortcut" };
    }
    if (!bridge || typeof bridge.launchWheelShortcut !== "function") {
        return { ok: false, outcome: "failed", message: "系统快捷方式桥尚未接入。", method: "shortcut" };
    }
    var name = str(entry.name).trim() || FALLBACK_NAME;
    try {
        return normalizeLaunch(bridge.launchWheelShortcut(name, str(entry.target).trim(), str(entry.arguments).trim()));
    } catch (error) {
        return { ok: false, outcome: "failed", message: "启动系统快捷方式失败：" + str(error.message || error), method: "shortcut" };
    }
}

function launchByIndex(index, items, bridge) {
    return launch(index, items, bridge);
}

if (typeof module !== "undefined" && module.exports) {
    module.exports = {
        MAX_COUNT: MAX_COUNT,
        SCHEMA_VERSION: SCHEMA_VERSION,
        PAGE_ID: PAGE_ID,
        TITLE: TITLE,
        ITEM_KIND: ITEM_KIND,
        FALLBACK_NAME: FALLBACK_NAME,
        ADDED_NAME: ADDED_NAME,
        DEFAULT_STORAGE_PATH: DEFAULT_STORAGE_PATH,
        defaults: defaults,
        clone: clone,
        cloneEntry: cloneEntry,
        deriveName: deriveName,
        validate: validate,
        sanitize: sanitize,
        parse: parse,
        serialize: serialize,
        loadFrom: loadFrom,
        saveTo: saveTo,
        commit: commit,
        add: add,
        remove: remove,
        move: move,
        moveUp: moveUp,
        moveDown: moveDown,
        update: update,
        reset: reset,
        equals: equals,
        expandEnv: expandEnv,
        iconCandidates: iconCandidates,
        classifyIconSource: classifyIconSource,
        toFileUrl: toFileUrl,
        iconFor: iconFor,
        initials: initials,
        buildPage: buildPage,
        shortcutsPage: shortcutsPage,
        itemId: itemId,
        indexOfItemId: indexOfItemId,
        entryAt: entryAt,
        launch: launch,
        launchByIndex: launchByIndex,
        normalizeLaunch: normalizeLaunch
    };
}
