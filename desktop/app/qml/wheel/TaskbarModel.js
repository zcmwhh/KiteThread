/*
 * TaskbarModel.js - the data side of the wheel's taskbar-apps page.
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * The list itself is real Windows UI Automation data supplied by
 * `desktop/app/src/win/taskbar_apps.rs` through the bridge (see that file's
 * "Lead integration" header). This library never invents apps: without a
 * snapshot the page is empty with an error, not a set of example entries.
 *
 * The taskbar-name parser and window-title token rules are ported from
 * QuickWheel (MIT, see LICENSES/MIT-QuickWheel.txt):
 *   src/QuickWheel.Core/TaskbarNameParser.cs
 *   src/QuickWheel/Services/WindowActivator.cs
 *
 * This is a traditional QML/Node script: no `.pragma library`, no `import`,
 * and `module.exports` only when Node defines `module`. In QML:
 *
 *   import "TaskbarModel.js" as TaskbarModel
 *   // bridge: an object with refreshTaskbarApps()/taskbarApps and
 *   //         activateTaskbarApp(appId, displayName), or null
 *   page = TaskbarModel.buildPage(TaskbarModel.refresh(bridge))
 *
 * Output page (the wheel shell's data contract, lead-confirmed):
 *   { id: "taskbar", title: "任务栏应用",
 *     items: [{ id: appId, label, icon, kind: "taskbar-app", subtitle, badge }],
 *     error, fromCache, capturedAt, empty }
 *
 * `icon` is a QML-Image-loadable URL (a data: URL when the bridge supplies
 * `iconPng` base64, otherwise ""). It is never a made-up `image://` URL.
 */

var PAGE_ID = "taskbar";
var TITLE = "任务栏应用";
var ITEM_KIND = "taskbar-app";
var FALLBACK_NAME = "任务栏应用";

// TaskbarNameParser.cs patterns, in JavaScript RegExp form. The pinned suffix
// is tried first, then the running suffix, then pinned again (QuickWheel does
// the same for shells whose markers arrive in the other order).
var PINNED_SUFFIX = /\s*(?:已固定到任务栏|已固定到工作列|固定到任务栏|固定到工作列|已固定|已釘選|已钉选|Pinned)\s*$/i;
var RUNNING_SUFFIX = /\s*[-–—·:：]\s*(\d+)\s*(?:个运行窗口|個執行中視窗|个运行中的窗口|个正在运行的窗口|running\s+windows?|running\s+window\(s\)|windows?\s+running|open\s+windows?)\s*$/i;
var TRIM_STATUS = /[ \t\-–—·:：]+$/;

function str(value) {
    return value == null ? "" : String(value);
}

function trimStatus(value) {
    return str(value).replace(TRIM_STATUS, "");
}

// Direct port of QuickWheel.Core.TaskbarNameParser.Parse.
function parseTaskbarName(accessibleName) {
    var raw = str(accessibleName).trim();
    if (raw.length === 0) {
        return { displayName: FALLBACK_NAME, isPinned: false, isRunning: false, windowCount: 0, rawName: raw };
    }

    var work = raw;
    var isPinned = false;
    var isRunning = false;
    var windowCount = 0;
    var match = PINNED_SUFFIX.exec(work);
    if (match) {
        isPinned = true;
        work = trimStatus(work.slice(0, match.index));
    }
    match = RUNNING_SUFFIX.exec(work);
    if (match) {
        isRunning = true;
        windowCount = parseInt(match[1], 10);
        if (!isFinite(windowCount) || windowCount < 0) windowCount = 0;
        work = trimStatus(work.slice(0, match.index));
    }
    if (!isPinned) {
        match = PINNED_SUFFIX.exec(work);
        if (match) {
            isPinned = true;
            work = trimStatus(work.slice(0, match.index));
        }
    }
    if (work.length === 0) work = raw;
    return { displayName: work, isPinned: isPinned, isRunning: isRunning, windowCount: windowCount, rawName: raw };
}

function numberOr(value, fallback) {
    var number = typeof value === "number" ? value : parseInt(str(value), 10);
    return isFinite(number) ? number : fallback;
}

function asBool(value) {
    return value === true || value === 1 || value === "1" || String(value).toLowerCase() === "true";
}

function iconFrom(raw) {
    if (!raw || typeof raw !== "object") return "";
    var direct = str(raw.iconUrl).trim();
    if (direct) {
        // Only URLs QML can load. A shell parsing name (shell:AppsFolder\…,
        // a .exe or .lnk path) is not an image URL; the taskbar page uses the
        // shell's fallback glyph until a bridge supplies an icon.
        if (/^(data:image\/|file:|qrc:|image:\/\/|https?:\/\/)/i.test(direct)) return direct;
    }
    var png = str(raw.iconPng).trim();
    if (!png) return "";
    if (/^data:image\//i.test(png)) return png;
    return "data:image/png;base64," + png;
}

/**
 * Decodes a snapshot from the bridge. Accepts the JSON string or the already
 * parsed object, and either the QuickWheel-style `{apps: [...]}` envelope or a
 * bare array. camelCase and snake_case fields are both accepted. Duplicate
 * Appids (Windows' UIA tree can briefly repeat one while animating) keep the
 * first occurrence; order is otherwise untouched.
 *
 * Returns { ok, apps, error, capturedAt, fromCache, empty } and never throws.
 */
function decode(snapshot) {
    var empty = { ok: true, apps: [], error: "", capturedAt: 0, fromCache: false, empty: true };
    if (snapshot === undefined || snapshot === null || snapshot === "") return empty;

    var value = snapshot;
    if (typeof snapshot === "string") {
        var text = snapshot.replace(/^\uFEFF/, "").trim();
        if (text.length === 0) return empty;
        try {
            value = JSON.parse(text);
        } catch (error) {
            return { ok: false, apps: [], error: "任务栏快照不是有效 JSON：" + String(error.message || error), capturedAt: 0, fromCache: false, empty: true };
        }
    }
    if (Array.isArray(value)) value = { apps: value };
    if (!value || typeof value !== "object") {
        return { ok: false, apps: [], error: "任务栏快照格式无效。", capturedAt: 0, fromCache: false, empty: true };
    }

    var apps = [];
    var seen = {};
    var rawApps = Array.isArray(value.apps) ? value.apps : [];
    for (var i = 0; i < rawApps.length; i++) {
        var item = rawApps[i];
        if (!item || typeof item !== "object") continue;
        var appId = str(item.appId !== undefined ? item.appId : (item.app_id !== undefined ? item.app_id : item.id)).trim();
        if (!appId) continue; // never fabricate an id for a click to use
        var key = appId.toLowerCase();
        if (seen[key]) continue;
        seen[key] = true;

        var rawName = str(item.rawName !== undefined ? item.rawName
            : (item.raw_name !== undefined ? item.raw_name
                : (item.accessibleName !== undefined ? item.accessibleName : item.name))).trim();
        var parsed = parseTaskbarName(rawName);
        var explicitName = str(item.displayName !== undefined ? item.displayName : item.display_name).trim();
        // Rust sets these flags from the UIA name. If a bridge only sends the
        // raw name, the parser above fills each missing flag in.
        var isPinned = item.isPinned !== undefined ? asBool(item.isPinned)
            : (item.is_pinned !== undefined ? asBool(item.is_pinned)
                : (item.pinned !== undefined ? asBool(item.pinned) : parsed.isPinned));
        var isRunning = item.isRunning !== undefined ? asBool(item.isRunning)
            : (item.is_running !== undefined ? asBool(item.is_running)
                : (item.running !== undefined ? asBool(item.running) : parsed.isRunning));
        var windowCount = numberOr(item.windowCount !== undefined ? item.windowCount
            : (item.window_count !== undefined ? item.window_count : item.count), parsed.windowCount);
        apps.push({
            appId: appId,
            rawName: rawName,
            displayName: explicitName || parsed.displayName,
            isPinned: isPinned,
            isRunning: isRunning,
            windowCount: windowCount < 0 ? 0 : windowCount,
            iconUrl: iconFrom(item)
        });
    }

    var error = typeof value.error === "string" ? value.error.trim() : "";
    var capturedAt = numberOr(value.capturedAt !== undefined ? value.capturedAt : value.captured_at, 0);
    return {
        ok: true,
        apps: apps,
        error: error,
        capturedAt: capturedAt,
        fromCache: asBool(value.fromCache !== undefined ? value.fromCache : value.from_cache),
        empty: apps.length === 0
    };
}

function subtitleFor(app) {
    var pieces = [];
    if (app.isRunning) pieces.push("运行中");
    else if (app.isPinned) pieces.push("已固定");
    if (app.windowCount > 1) pieces.push(app.windowCount + " 个窗口");
    return pieces.join(" · ");
}

/**
 * Builds the data-driven page consumed by QuickWheelWindow.qml. `options.title`
 * overrides the Chinese default; everything else is fixed by the shell contract.
 * Decoding is idempotent on an already decoded state.
 */
function buildPage(snapshot, options) {
    var state = decode(snapshot);
    var opts = options || {};
    var items = [];
    for (var i = 0; i < state.apps.length; i++) {
        var app = state.apps[i];
        items.push({
            id: app.appId,
            label: app.displayName || app.rawName || app.appId,
            icon: app.iconUrl || "",
            kind: ITEM_KIND,
            subtitle: subtitleFor(app),
            badge: app.windowCount > 1 ? String(app.windowCount) : ""
        });
    }
    return {
        id: PAGE_ID,
        title: opts.title || TITLE,
        items: items,
        error: state.error,
        fromCache: state.fromCache,
        capturedAt: state.capturedAt,
        empty: items.length === 0,
        // Optional per-page copy QuickWheelWindow.qml already understands.
        emptyTitle: state.error.length > 0 ? "无法读取任务栏应用" : "未找到任务栏应用",
        emptyHint: state.error.length > 0 ? state.error : "请固定或打开应用后再试。"
    };
}

function readSnapshot(bridge) {
    if (!bridge) return undefined;
    if (typeof bridge.taskbarApps === "string") return bridge.taskbarApps;
    if (typeof bridge.taskbarAppsJson === "string") return bridge.taskbarAppsJson;
    var property = bridge.taskbarApps;
    if (property && typeof property === "object") return property;
    return undefined;
}

function bridgeAvailable(bridge) {
    return !!bridge && (typeof bridge.refreshTaskbarApps === "function" || typeof bridge.activateTaskbarApp === "function" ||
        typeof bridge.taskbarApps === "string");
}

/**
 * Asks the bridge for a fresh snapshot and decodes it.
 *
 * Bridge contract (implemented by the lead around win/taskbar_apps.rs):
 *   refreshTaskbarApps(): JSON string, or undefined while updating the
 *                         taskbarApps property
 *   taskbarApps:          JSON string (property)
 * An invalid/absent bridge yields an empty error state, never fake apps.
 */
function refresh(bridge) {
    if (!bridge) {
        return { ok: false, apps: [], error: "任务栏应用桥尚未接入。", capturedAt: 0, fromCache: false, empty: true };
    }
    var raw;
    try {
        if (typeof bridge.refreshTaskbarApps === "function") raw = bridge.refreshTaskbarApps();
    } catch (error) {
        return {
            ok: false, apps: [], error: "读取任务栏应用失败：" + String(error.message || error),
            capturedAt: 0, fromCache: false, empty: true
        };
    }
    if (raw === undefined || raw === null || raw === "") raw = readSnapshot(bridge);
    if (raw === undefined || raw === null || raw === "") {
        var state = decode(null);
        if (!bridgeAvailable(bridge)) state.error = "任务栏应用桥未提供快照接口。";
        return state;
    }
    return decode(raw);
}

function normalizeActivation(result) {
    if (result === undefined || result === null || result === "") {
        return { ok: true, outcome: "ok", message: "", method: "bridge" };
    }
    if (typeof result === "string") {
        var parsed;
        try { parsed = JSON.parse(result); } catch (error) {
            return { ok: true, outcome: "ok", message: result, method: "bridge" };
        }
        if (parsed && typeof parsed === "object") return normalizeActivation(parsed);
        return { ok: true, outcome: "ok", message: result, method: "bridge" };
    }
    if (typeof result !== "object") {
        return { ok: true, outcome: "ok", message: String(result), method: "bridge" };
    }
    var outcome = str(result.outcome) || (result.ok === false ? "failed" : "ok");
    var message = str(result.message);
    var method = str(result.method) || "bridge";
    var ok = result.ok !== undefined ? asBool(result.ok) : outcome !== "failed";
    return { ok: ok, outcome: outcome, message: message, method: method };
}

/**
 * Switches to the app's open window, or launches it (the Rust side decides).
 * `appOrId` is an item from buildPage(), a decoded app, or an app id string.
 * The bridge's activateTaskbarApp(appId, displayName) returns an
 * Activation JSON string (or nothing); failures come back as {ok:false}.
 */
function activate(appOrId, bridge, displayName) {
    var appId = "";
    var label = "";
    if (appOrId && typeof appOrId === "object") {
        appId = str(appOrId.appId !== undefined ? appOrId.appId : appOrId.id).trim();
        label = str(appOrId.displayName !== undefined ? appOrId.displayName
            : (appOrId.label !== undefined ? appOrId.label : appOrId.rawName)).trim();
    } else {
        appId = str(appOrId).trim();
    }
    if (!appId) {
        return { ok: false, outcome: "failed", message: "缺少任务栏应用 Appid。", method: "none" };
    }
    if (!bridge || typeof bridge.activateTaskbarApp !== "function") {
        return { ok: false, outcome: "failed", message: "任务栏应用桥尚未接入。", method: "none" };
    }
    try {
        return normalizeActivation(bridge.activateTaskbarApp(appId, label || str(displayName).trim() || appId));
    } catch (error) {
        return { ok: false, outcome: "failed", message: "切换任务栏应用失败：" + String(error.message || error), method: "none" };
    }
}

var activateApp = activate;

if (typeof module !== "undefined" && module.exports) {
    module.exports = {
        PAGE_ID: PAGE_ID,
        TITLE: TITLE,
        ITEM_KIND: ITEM_KIND,
        FALLBACK_NAME: FALLBACK_NAME,
        parseTaskbarName: parseTaskbarName,
        decode: decode,
        buildPage: buildPage,
        refresh: refresh,
        activate: activate,
        activateApp: activateApp,
        normalizeActivation: normalizeActivation,
        bridgeAvailable: bridgeAvailable
    };
}
