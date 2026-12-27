/*
 * WheelSettingsStore.js — persisted settings for the fork's QuickWheel.
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Traditional QML/Node script (no .pragma library, no imports). The host
 * injects persistence through AppController.wheelSettings()/setWheelSettings();
 * this file owns the schema, defaults, validation and page ordering.
 *
 * First-version module catalogue: only built-in pages are accepted. The
 * "phone" page is the default first page and is locked on; taskbar and
 * shortcuts can be disabled and reordered after it. No third-party QML is
 * ever loaded by id.
 */

var VERSION = 1;
var HOLD_MIN = 80, HOLD_MAX = 2000, HOLD_STEP = 10;
var DEAD_ZONE_MIN = 40, DEAD_ZONE_MAX = 120;
var RADIUS_MIN = 210, RADIUS_MAX = 320;
var PHONE_MODULES = ["notifications", "messages", "calls", "apps", "photos"];
var TRIGGER_KEYS = ["CapsLock", "RightAlt", "F8", "F9", "F10", "MiddleMouse", "XButton1", "XButton2"];

// The registry of pages this build knows how to draw without loading code by
// id. Entries are copied whenever they enter a settings object.
// `defaultEnabled: false` marks a module added after the first release: it is
// appended to an older saved list switched OFF, so enabling it is a choice and
// existing users see no change until they turn it on.
var PAGE_CATALOG = [
    {
        id: "phone", title: "手机功能", icon: "phone", locked: true, defaultEnabled: true,
        subtitle: "通知、消息、通话、照片、应用"
    },
    {
        id: "taskbar", title: "任务栏应用", icon: "apps", locked: false, defaultEnabled: true,
        subtitle: "任务栏中固定和运行中的应用"
    },
    {
        id: "shortcuts", title: "系统快捷方式", icon: "bolt", locked: false, defaultEnabled: true,
        subtitle: "自定义的系统快捷方式（最多 24 项）"
    },
    {
        id: "toggles", title: "手机快捷开关", icon: "flashlight", locked: false, defaultEnabled: false,
        subtitle: "勿扰、手电筒、Wi‑Fi、蓝牙与定位"
    },
    {
        id: "actions", title: "常用操作", icon: "copy", locked: false, defaultEnabled: false,
        subtitle: "发送剪贴板、暂停通知、立即同步"
    }
];

function str(value) {
    return value == null ? "" : String(value);
}

function clampNumber(value, fallback, min, max) {
    var n = typeof value === "number" ? value : parseFloat(str(value));
    if (!isFinite(n)) n = fallback;
    return Math.max(min, Math.min(max, n));
}

function cloneCatalogPage(id) {
    for (var i = 0; i < PAGE_CATALOG.length; i++) {
        if (PAGE_CATALOG[i].id === id) {
            return {
                id: PAGE_CATALOG[i].id,
                title: PAGE_CATALOG[i].title,
                subtitle: PAGE_CATALOG[i].subtitle,
                icon: PAGE_CATALOG[i].icon,
                locked: PAGE_CATALOG[i].locked,
                enabled: PAGE_CATALOG[i].defaultEnabled !== false
            };
        }
    }
    return null;
}

function defaultPages() {
    var pages = [];
    for (var i = 0; i < PAGE_CATALOG.length; i++)
        pages.push(cloneCatalogPage(PAGE_CATALOG[i].id));
    return pages;
}

/** Fresh defaults; the caller may mutate the returned object; no sharing. */
function defaults() {
    return {
        version: VERSION,
        triggerKey: "CapsLock",
        holdThresholdMs: 280,
        deadZone: 64,
        radius: 252,
        mode: "screen",
        defaultPhoneModule: "notifications",
        pages: defaultPages()
    };
}

function normalizeMode(value) {
    var m = str(value).toLowerCase();
    if (m === "cursor" || m === "cursorfollow" || m === "cursor-follow" || m === "follow")
        return "cursor";
    return "screen";
}

function normalizeTrigger(value) {
    var s = str(value);
    for (var i = 0; i < TRIGGER_KEYS.length; i++) {
        if (TRIGGER_KEYS[i].toLowerCase() === s.toLowerCase()) return TRIGGER_KEYS[i];
    }
    return "CapsLock";
}

function normalizePhoneModule(value) {
    var s = str(value);
    for (var i = 0; i < PHONE_MODULES.length; i++) {
        if (PHONE_MODULES[i] === s) return s;
    }
    return "notifications";
}

/**
 * Rebuilds the page list from untrusted JSON:
 *   - unknown ids are dropped (never executed);
 *   - duplicate ids collapse to their first occurrence;
 *   - phone is always first and enabled (the default first page);
 *   - pages missing from the saved list are appended in catalogue order;
 *   - locked pages cannot be disabled.
 * Returns fresh descriptors.
 */
function normalizePages(input) {
    // QML converts a JS array crossing a `var` signal boundary into a
    // QVariantList (an array-like object), for which Array.isArray is false.
    // Treat both real arrays and QML sequences as lists; falling back to []
    // would silently reset the pages to defaults and re-enable shortcuts.
    var saved = input && typeof input === "object" && typeof input.length === "number" ? input : [];
    var result = [cloneCatalogPage("phone")];
    var seen = { phone: true };
    var i, id, desc;
    for (i = 0; i < saved.length; i++) {
        var raw = saved[i];
        id = raw && typeof raw === "object" ? str(raw.id) : str(raw);
        if (!id || seen[id]) continue;
        desc = cloneCatalogPage(id);
        if (!desc) continue;
        desc.enabled = raw && typeof raw === "object" ? raw.enabled !== false : true;
        if (desc.locked) desc.enabled = true;
        seen[id] = true;
        result.push(desc);
    }
    for (i = 0; i < PAGE_CATALOG.length; i++) {
        id = PAGE_CATALOG[i].id;
        if (seen[id]) continue;
        desc = cloneCatalogPage(id);
        seen[id] = true;
        result.push(desc);
    }
    return result;
}

/**
 * Parses persisted JSON. Missing/empty returns defaults (ok=true, missing=true).
 * Malformed JSON returns defaults with ok=false and an error, never throws.
 * Valid fields are clamped to the ranges the settings UI exposes.
 */
function parse(raw) {
    var missing = raw === undefined || raw === null || str(raw).trim() === "";
    if (missing) return { ok: true, missing: true, errors: [], settings: defaults() };
    var value = raw;
    if (typeof raw === "string") {
        try {
            value = JSON.parse(raw.replace(/^\uFEFF/, "").trim());
        } catch (error) {
            return {
                ok: false, missing: false,
                errors: ["快捷轮盘设置不是有效 JSON：" + str(error.message || error)],
                settings: defaults()
            };
        }
    }
    if (!value || typeof value !== "object" || Array.isArray(value)) {
        return {
            ok: false, missing: false,
            errors: ["快捷轮盘设置格式无效，已使用默认值。"],
            settings: defaults()
        };
    }
    var d = defaults();
    var hold = Math.round(clampNumber(value.holdThresholdMs, d.holdThresholdMs, HOLD_MIN, HOLD_MAX) / HOLD_STEP) * HOLD_STEP;
    hold = Math.max(HOLD_MIN, Math.min(HOLD_MAX, hold));
    var settings = {
        version: VERSION,
        triggerKey: normalizeTrigger(value.triggerKey),
        holdThresholdMs: hold,
        deadZone: clampNumber(value.deadZone, d.deadZone, DEAD_ZONE_MIN, DEAD_ZONE_MAX),
        radius: clampNumber(value.radius, d.radius, RADIUS_MIN, RADIUS_MAX),
        mode: normalizeMode(value.mode),
        defaultPhoneModule: normalizePhoneModule(value.defaultPhoneModule),
        pages: normalizePages(value.pages)
    };
    return { ok: true, missing: false, errors: [], settings: settings };
}

/** Canonical JSON written to wheel-settings.json. */
function serialize(settings) {
    var s = settings || defaults();
    var pages = normalizePages(s.pages).map(function (p) {
        return { id: p.id, enabled: p.enabled !== false };
    });
    return JSON.stringify({
        version: VERSION,
        triggerKey: normalizeTrigger(s.triggerKey),
        holdThresholdMs: Math.max(HOLD_MIN, Math.min(HOLD_MAX, Math.round(Number(s.holdThresholdMs) || 280))),
        deadZone: Math.max(DEAD_ZONE_MIN, Math.min(DEAD_ZONE_MAX, Number(s.deadZone) || 64)),
        radius: Math.max(RADIUS_MIN, Math.min(RADIUS_MAX, Number(s.radius) || 252)),
        mode: normalizeMode(s.mode),
        defaultPhoneModule: normalizePhoneModule(s.defaultPhoneModule),
        pages: pages
    });
}

/** Returns a new settings object with `patch` applied and re-normalised. */
function withChanges(settings, patch) {
    var next = parse(serialize(settings)).settings;
    if (patch && typeof patch === "object") {
        var allowed = ["triggerKey", "holdThresholdMs", "deadZone", "radius", "mode", "defaultPhoneModule"];
        for (var i = 0; i < allowed.length; i++) {
            if (Object.prototype.hasOwnProperty.call(patch, allowed[i]))
                next[allowed[i]] = patch[allowed[i]];
        }
        if (Object.prototype.hasOwnProperty.call(patch, "pages"))
            next.pages = patch.pages;
    }
    return parse(serialize(next)).settings;
}

/** Enables/disables a non-locked page; returns a new settings object. */
function setPageEnabled(settings, id, enabled) {
    var next = parse(serialize(settings)).settings;
    for (var i = 0; i < next.pages.length; i++) {
        if (next.pages[i].id === id && !next.pages[i].locked)
            next.pages[i].enabled = enabled === true;
    }
    return parse(serialize(next)).settings;
}

/**
 * Moves a non-locked page to `toIndex` (the phone page is pinned at 0).
 * Returns a new settings object; an invalid move leaves the order unchanged.
 */
function movePage(settings, id, toIndex) {
    var next = parse(serialize(settings)).settings;
    var from = -1, i;
    for (i = 0; i < next.pages.length; i++)
        if (next.pages[i].id === id) { from = i; break; }
    if (from < 0 || next.pages[from].locked) return next;
    var target = Math.round(Number(toIndex));
    if (!isFinite(target)) return next;
    target = Math.max(1, Math.min(next.pages.length - 1, target));
    var moved = next.pages.splice(from, 1)[0];
    next.pages.splice(target, 0, moved);
    return parse(serialize(next)).settings;
}

/**
 * Applies the full descriptor array emitted by WheelSettingsPanel.pagesEdited
 * (or pageToggled/pageMoved results): only enabled/order for known built-ins
 * survive; phone stays first.
 */
function withPages(settings, pages) {
    var next = parse(serialize(settings)).settings;
    next.pages = normalizePages(pages);
    return parse(serialize(next)).settings;
}

/** Page ids in the order the wheel should show them (only enabled pages). */
function enabledPageIds(settings) {
    var s = settings || defaults();
    var pages = normalizePages(s.pages);
    var ids = [];
    for (var i = 0; i < pages.length; i++)
        if (pages[i].enabled !== false) ids.push(pages[i].id);
    return ids;
}

if (typeof module !== "undefined" && module.exports) {
    module.exports = {
        VERSION: VERSION,
        PAGE_CATALOG: PAGE_CATALOG,
        PHONE_MODULES: PHONE_MODULES,
        TRIGGER_KEYS: TRIGGER_KEYS,
        defaults: defaults,
        normalizePages: normalizePages,
        parse: parse,
        serialize: serialize,
        withChanges: withChanges,
        setPageEnabled: setPageEnabled,
        movePage: movePage,
        withPages: withPages,
        enabledPageIds: enabledPageIds
    };
}
