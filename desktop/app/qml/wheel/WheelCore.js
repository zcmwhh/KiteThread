/*
 * WheelCore.js - pure wheel interaction logic ported from QuickWheel
 * (MIT, v1.6.0, https://github.com/zcmwhh/QuickWheel).
 *
 * Upstream sources (C#):
 *   src/QuickWheel.Core/WheelMath.cs
 *   src/QuickWheel.Core/WheelMotion.cs
 *   src/QuickWheel.Core/WheelPageCycle.cs
 *   src/QuickWheel.Core/WheelShortcuts.cs
 *   src/QuickWheel.Core/JoystickVector.cs
 *   src/QuickWheel.Core/WheelModes.cs
 *   src/QuickWheel.Core/StartupModes.cs
 *   src/QuickWheel.Core/Hotkeys.cs
 *   src/QuickWheel.Core/AppConfig.cs                    (limits / defaults only)
 *   src/QuickWheel/UI/WheelControl.cs                   (layout + motion constants only)
 *   src/QuickWheel/Services/TriggerController.cs        (pure selection helpers only)
 *
 * This file is a traditional script: no import/export, no bundler, no npm packages and no
 * dependence on DOM, Qt classes, WPF, timers or I/O. It can be imported from QML as
 *
 *     import "../wheel/WheelCore.js" as WheelCore
 *
 * and loaded from Node with require("./WheelCore.js"). No `.pragma library` line is used,
 * so the very same file stays valid JavaScript for Node; the module is stateless apart
 * from JoystickVector instances, which own their accumulator.
 *
 * Conventions
 *   - Functions are camelCase; constants are UPPER_SNAKE_CASE.
 *   - C# ArgumentOutOfRangeException becomes RangeError (same preconditions).
 *   - Angles use screen conventions like WPF: 0 deg = right, 90 deg = down, first sector
 *     centred at the top (-90 deg). Sectors are ordered clockwise.
 *   - The C# `WheelSector` record maps to { centerDegrees, startDegrees, sweepDegrees }.
 *   - `WheelShortcut` maps to { name, target, arguments, iconPath } (all strings).
 *   - Time is seconds for WheelMotion and milliseconds for WheelLayout transition values.
 *   - Shortcut list helpers never mutate their input.
 *
 * Exported API (see each section for the C# counterpart):
 *   ConfigLimits / AppDefaults      limits and default values from AppConfig.cs
 *   WheelMath                       FIRST_CENTER_DEGREES, normalizeAngle, getSector,
 *                                   getSeparatorAngles, getSelectionIndex, getDistance
 *   WheelMotion                     constants + clamp01, easeOutCubic, springBack,
 *                                   iconScale, iconLift, glowAlpha, rippleRadius, rippleAlpha
 *   WheelPageCycle                  next(currentIndex, pageCount)
 *   JoystickVector(maxRadiusPx)     x, y, magnitude, maxRadiusPx, add(dx,dy), reset()
 *   WheelShortcuts                  DEFAULT_COUNT, createDefaults, sanitizeEntry,
 *                                   validateList, entryEquals, listsEqual, cloneList,
 *                                   cloneEntry, deriveName
 *   Hotkeys                         DEFAULT_ID, OPTIONS, tryGet(id)->{found,option},
 *                                   getOption, isSupported, getDisplayName
 *   WheelModes                      SCREEN_CENTER, CURSOR_FOLLOW, DEFAULT, ALL,
 *                                   isSupported, normalize
 *   StartupModes                    NONE, NORMAL, ADMIN, DEFAULT, isSupported, normalize, resolve
 *   WheelSelection                  deadZonePx, joystickMaxRadiusPx, indexFromVector,
 *                                   indexFromPointer, angleDegrees, normalizeIndex
 *   WheelLayout                     transition constants, compute(radius, deadZone, count),
 *                                   selectionBlend, selectionProgress
 *   angularDifference(a, b)         shortest distance between two angles
 *
 * Page models are NOT built here. The NectarLink wheel shell's lead-confirmed contract is
 * owned by TaskbarModel.js / ShortcutStore.js: page ids "taskbar" / "shortcuts", item kinds
 * "taskbar-app" / "shortcut", items { id, label, icon, kind, subtitle, badge }. The former
 * upstream-shaped WheelPages helper (legacy keys "taskbar-apps"/"system-shortcuts") was
 * removed so nothing can feed the wrong shape to QuickWheelWindow.qml. Use
 * WheelPageCycle.next(currentIndex, pageCount) to cycle any assembled deck.
 *
 * Ported behaviour lives in the sections below; nothing here touches Rust/QML UI code.
 */

/* ---------------------------------------------------------------------------------------
 * Small internal helpers (not exported individually)
 * ------------------------------------------------------------------------------------- */

// .NET Char.IsWhiteSpace set. Used instead of String#trim() so trimming matches C#
// string.Trim() (which does not trim U+FEFF but does trim U+0085 and U+3000).
var DOTNET_WHITESPACE_CLASS = "[\\u0009-\\u000D\\u0020\\u0085\\u00A0\\u1680\\u2000-\\u200A\\u2028\\u2029\\u202F\\u205F\\u3000]";
var TRIM_START_RE = new RegExp("^" + DOTNET_WHITESPACE_CLASS + "+");
var TRIM_END_RE = new RegExp(DOTNET_WHITESPACE_CLASS + "+$");

function isFiniteNumber(value) {
    return typeof value === "number" && isFinite(value);
}

function clampNumber(value, min, max) {
    if (value < min) return min;
    if (value > max) return max;
    return value;
}

function asString(value) {
    return value == null ? "" : String(value);
}

function trimStartDotNet(value) {
    return asString(value).replace(TRIM_START_RE, "");
}

function trimEndDotNet(value) {
    return asString(value).replace(TRIM_END_RE, "");
}

function trimDotNet(value) {
    return trimEndDotNet(trimStartDotNet(value));
}

function isNullOrWhiteSpace(value) {
    return value == null || trimDotNet(value).length === 0;
}

// C# Math.Round(double, digits) is banker's rounding. Only used to smooth atan2 noise in
// WheelMath.getSelectionIndex; exact half-way values do not occur for real atan2 output,
// but reproducing half-to-even keeps this numeric port deterministic.
function roundHalfEven(value, digits) {
    var factor = Math.pow(10, digits);
    var scaled = value * factor;
    var lower = Math.floor(scaled);
    var fraction = scaled - lower;
    if (fraction > 0.5) return (lower + 1) / factor;
    if (fraction < 0.5) return lower / factor;
    return (lower % 2 === 0 ? lower : lower + 1) / factor;
}

function angularDifference(a, b) {
    var difference = Math.abs(WheelMath.normalizeAngle(a) - WheelMath.normalizeAngle(b));
    return Math.min(difference, 360.0 - difference);
}

/* ---------------------------------------------------------------------------------------
 * ConfigLimits / AppDefaults - src/QuickWheel.Core/AppConfig.cs
 *   ConfigLimits lines 7-17, AppConfig lines 22-25 and CreateDefault lines 53-59.
 * ------------------------------------------------------------------------------------- */

var ConfigLimits = {
    HOLD_THRESHOLD_MIN_MS: 80,
    HOLD_THRESHOLD_MAX_MS: 2000,
    DEAD_ZONE_MIN_DIP: 40,
    DEAD_ZONE_MAX_DIP: 120,
    WHEEL_RADIUS_MIN_DIP: 210,
    WHEEL_RADIUS_MAX_DIP: 320,
    WHEEL_SHORTCUT_MAX_COUNT: 24,
    WHEEL_SHORTCUT_NAME_MAX_LENGTH: 30,
    WHEEL_SHORTCUT_TARGET_MAX_LENGTH: 1024,
    WHEEL_SHORTCUT_ARGUMENTS_MAX_LENGTH: 512,
    WHEEL_SHORTCUT_ICON_PATH_MAX_LENGTH: 1024
};

var AppDefaults = {
    SCHEMA_VERSION: 2,
    HOTKEY: "CapsLock",
    HOLD_THRESHOLD_MS: 280,
    DEAD_ZONE_DIP: 64,
    WHEEL_RADIUS_DIP: 252,
    WHEEL_MODE: "ScreenCenter",
    AUTO_START: true,
    STARTUP_MODE: "Normal"
};

/* ---------------------------------------------------------------------------------------
 * WheelMath - src/QuickWheel.Core/WheelMath.cs
 * ------------------------------------------------------------------------------------- */

var WheelMath = {
    FIRST_CENTER_DEGREES: -90.0,

    // Non-finite input becomes 0, like double.IsFinite in the C# source. Inputs are NOT
    // clamped into [0, 360); the result is `degrees % 360` plus 360 when negative.
    normalizeAngle: function (degrees) {
        if (!isFiniteNumber(degrees)) return 0;
        var value = degrees % 360.0;
        return value < 0 ? value + 360.0 : value;
    },

    // Throws RangeError when count <= 0 or index is outside [0, count), mirroring the two
    // ArgumentOutOfRangeException checks in the C# method.
    getSector: function (index, count) {
        if (count <= 0) throw new RangeError("count must be greater than 0");
        if (index < 0 || index >= count) throw new RangeError("index must be in [0, count)");
        var sweep = 360.0 / count;
        var center = WheelMath.FIRST_CENTER_DEGREES + index * sweep;
        return {
            centerDegrees: WheelMath.normalizeAngle(center),
            startDegrees: WheelMath.normalizeAngle(center - sweep / 2.0),
            sweepDegrees: sweep
        };
    },

    // Returns [] for count <= 1 (including 0 and negative counts), otherwise count angles.
    getSeparatorAngles: function (count) {
        if (count <= 1) return [];
        var sweep = 360.0 / count;
        var firstBoundary = WheelMath.FIRST_CENTER_DEGREES - sweep / 2.0;
        var result = [];
        for (var i = 0; i < count; i++) {
            result.push(WheelMath.normalizeAngle(firstBoundary + i * sweep));
        }
        return result;
    },

    // Sector index for a displacement from the wheel centre, or -1 inside the centre dead
    // zone / when there are no items. Angular boundaries belong to the next clockwise
    // sector. NaN/Infinity inputs and a negative dead zone return -1.
    getSelectionIndex: function (dx, dy, count, deadZone) {
        if (count <= 0) return -1;
        if (!isFiniteNumber(dx) || !isFiniteNumber(dy) ||
            !isFiniteNumber(deadZone) || deadZone < 0) {
            return -1;
        }
        if (count === 1) {
            return dx * dx + dy * dy < deadZone * deadZone ? -1 : 0;
        }
        if (dx * dx + dy * dy < deadZone * deadZone) return -1;

        // Round away tiny atan2/cos/sin errors so exact cardinal boundaries map
        // deterministically (and belong to the next clockwise sector).
        var angle = WheelMath.normalizeAngle(
            roundHalfEven(Math.atan2(dy, dx) * 180.0 / Math.PI, 9)
        );
        var sweep = 360.0 / count;
        var firstBoundary = WheelMath.normalizeAngle(
            WheelMath.FIRST_CENTER_DEGREES - sweep / 2.0
        );
        var offset = WheelMath.normalizeAngle(angle - firstBoundary);
        var index = Math.floor(offset / sweep);
        return clampNumber(index, 0, count - 1);
    },

    getDistance: function (dx, dy) {
        return Math.sqrt(dx * dx + dy * dy);
    }
};

/* ---------------------------------------------------------------------------------------
 * WheelMotion - src/QuickWheel.Core/WheelMotion.cs
 * One-shot selection curves: spring scale, lift, glow and ripple.
 * ------------------------------------------------------------------------------------- */

var WheelMotion = {
    SELECTION_DURATION_SECONDS: 0.34,
    ICON_SCALE_GAIN: 0.085,
    ICON_LIFT_DIP: 3.0,
    GLOW_OPACITY: 0.55,
    RIPPLE_EXTRA_DIP: 18.0,
    RIPPLE_MAX_OPACITY: 0.38,

    // Non-finite progress clamps to zero (C# checks double.IsFinite first).
    clamp01: function (progress) {
        if (!isFiniteNumber(progress)) return 0;
        return clampNumber(progress, 0.0, 1.0);
    },

    easeOutCubic: function (progress) {
        var p = WheelMotion.clamp01(progress);
        var inverse = 1.0 - p;
        return 1.0 - inverse * inverse * inverse;
    },

    // Ease-out-back: starts at 0, overshoots slightly, settles at 1.
    springBack: function (progress) {
        var p = WheelMotion.clamp01(progress);
        var c1 = 1.70158;
        var c3 = c1 + 1.0;
        var x = p - 1.0;
        return 1.0 + c3 * x * x * x + c1 * x * x;
    },

    iconScale: function (progress) {
        return 1.0 + WheelMotion.ICON_SCALE_GAIN * WheelMotion.springBack(progress);
    },

    iconLift: function (progress) {
        return WheelMotion.ICON_LIFT_DIP * WheelMotion.easeOutCubic(progress);
    },

    glowAlpha: function (progress) {
        return WheelMotion.GLOW_OPACITY * WheelMotion.easeOutCubic(progress);
    },

    rippleRadius: function (progress, baseRadiusDip) {
        return baseRadiusDip + WheelMotion.RIPPLE_EXTRA_DIP * WheelMotion.easeOutCubic(progress);
    },

    rippleAlpha: function (progress) {
        var p = WheelMotion.clamp01(progress);
        return p >= 1.0 ? 0.0 : WheelMotion.RIPPLE_MAX_OPACITY * (1.0 - p);
    }
};

/* ---------------------------------------------------------------------------------------
 * WheelPageCycle - src/QuickWheel.Core/WheelPageCycle.cs
 * ------------------------------------------------------------------------------------- */

var WheelPageCycle = {
    // Returns -1 when there are no pages; otherwise wraps to the next page. Out-of-range
    // current indexes are clamped into [0, pageCount - 1] before advancing.
    next: function (currentIndex, pageCount) {
        if (pageCount <= 0) return -1;
        var safeCurrent = clampNumber(currentIndex, 0, pageCount - 1);
        return (safeCurrent + 1) % pageCount;
    }
};

/* ---------------------------------------------------------------------------------------
 * JoystickVector - src/QuickWheel.Core/JoystickVector.cs
 * Bounded relative-mouse stick. Accumulates added deltas, clamps to the rim and holds its
 * position without decay until Reset() is called.
 * ------------------------------------------------------------------------------------- */

function JoystickVector(maxRadiusPx) {
    if (!isFiniteNumber(maxRadiusPx) || maxRadiusPx <= 0) {
        throw new RangeError("maxRadiusPx must be a finite number greater than 0");
    }
    this._maxRadiusPx = maxRadiusPx;
    this._x = 0;
    this._y = 0;
}

Object.defineProperty(JoystickVector.prototype, "maxRadiusPx", {
    enumerable: true,
    get: function () { return this._maxRadiusPx; }
});
Object.defineProperty(JoystickVector.prototype, "x", {
    enumerable: true,
    get: function () { return this._x; }
});
Object.defineProperty(JoystickVector.prototype, "y", {
    enumerable: true,
    get: function () { return this._y; }
});
Object.defineProperty(JoystickVector.prototype, "magnitude", {
    enumerable: true,
    get: function () { return Math.sqrt(this._x * this._x + this._y * this._y); }
});

JoystickVector.prototype.reset = function () {
    this._x = 0;
    this._y = 0;
};

// Adds one relative mouse delta, clamps the resulting position to the rim, and returns true
// when the position changed. A zero delta returns false and leaves the position untouched.
JoystickVector.prototype.add = function (dx, dy) {
    if (dx === 0 && dy === 0) return false;
    var nextX = this._x + dx;
    var nextY = this._y + dy;
    var length = Math.sqrt(nextX * nextX + nextY * nextY);
    if (length > this._maxRadiusPx) {
        nextX = nextX / length * this._maxRadiusPx;
        nextY = nextY / length * this._maxRadiusPx;
    }
    this._x = nextX;
    this._y = nextY;
    return true;
};

/* ---------------------------------------------------------------------------------------
 * WheelShortcuts - src/QuickWheel.Core/WheelShortcuts.cs
 * Shortcut records, the 8 built-in defaults, sanitising and validation (max 24 entries,
 * name <= 30, target <= 1024, arguments <= 512, icon path <= 1024 characters).
 * ------------------------------------------------------------------------------------- */

function shortcutClone(source) {
    return {
        name: asString(source && source.name),
        target: asString(source && source.target),
        arguments: asString(source && source.arguments),
        iconPath: asString(source && source.iconPath)
    };
}

// C# WheelShortcuts.Clip: trim, then cut to maxLength UTF-16 code units and trim the cut
// end again. Kept private; SanitizeEntry is the public entry point.
function clip(value, maxLength) {
    var trimmed = trimDotNet(value);
    if (trimmed.length <= maxLength) return trimmed;
    return trimEndDotNet(trimmed.substring(0, maxLength));
}

function fileNameOf(path) {
    var slash = Math.max(path.lastIndexOf("/"), path.lastIndexOf("\\"));
    return slash >= 0 ? path.substring(slash + 1) : path;
}

function fileNameWithoutExtension(file) {
    var dot = file.lastIndexOf(".");
    return dot >= 0 ? file.substring(0, dot) : file;
}

// Returns the .NET `uri.Host` equivalent for the scheme forms that can yield a host, or
// null when the target should take the file/path branch. This deliberately avoids the
// WHATWG URL class (not available in older QML JS engines). It covers ordinary
// `scheme://host[:port][/...]`, userinfo, bracketed IPv6 literals and `mailto:` hosts,
// which is enough for shortcut names; exotic .NET Uri canonicalisation is not replicated.
var URI_SCHEME_RE = /^([A-Za-z][A-Za-z0-9+.\-]*):/;

function uriHostOf(target) {
    var match = URI_SCHEME_RE.exec(target);
    if (!match) return null;
    var scheme = match[1].toLowerCase();
    if (scheme === "file" || scheme.length === 1) return null; // file: and C:\ are files
    var rest = target.substring(match[0].length);
    var host = "";
    if (rest.substring(0, 2) === "//") {
        var afterSlashes = rest.replace(/^\/+/, "");
        var end = afterSlashes.search(/[\/?#\\]/);
        var authority = end < 0 ? afterSlashes : afterSlashes.substring(0, end);
        var at = authority.lastIndexOf("@");
        if (at >= 0) authority = authority.substring(at + 1);
        if (authority.charAt(0) === "[") {
            var close = authority.indexOf("]");
            host = close >= 0 ? authority.substring(0, close + 1) : authority;
        } else {
            var colon = authority.indexOf(":");
            host = colon >= 0 ? authority.substring(0, colon) : authority;
        }
    } else if (scheme === "mailto") {
        var address = rest.split("?")[0];
        var addressAt = address.lastIndexOf("@");
        host = addressAt >= 0 ? address.substring(addressAt + 1) : "";
    }
    // .NET Uri.Host is lower-cased (the authority may be written "Example.COM").
    return host.toLowerCase();
}

// Port of the private DeriveName(target): a host for non-file absolute URIs, otherwise the
// file name without extension, falling back to the literal "快捷方式". The file-name part
// mirrors Path.GetFileName/GetFileNameWithoutExtension on Windows separators.
function deriveShortcutName(target) {
    var host = uriHostOf(target);
    if (host !== null) {
        return clip(isNullOrWhiteSpace(host) ? target : host,
            ConfigLimits.WHEEL_SHORTCUT_NAME_MAX_LENGTH);
    }
    var file = target.indexOf("\\") >= 0 || target.indexOf("/") >= 0
        ? fileNameOf(target)
        : target;
    if (/^[A-Za-z]:/.test(file)) file = file.substring(2); // "C:" drive spec is not a name
    var derived = fileNameWithoutExtension(file);
    if (trimDotNet(derived).length === 0) derived = "快捷方式";
    return clip(derived, ConfigLimits.WHEEL_SHORTCUT_NAME_MAX_LENGTH);
}

var WheelShortcuts = {
    DEFAULT_COUNT: 8,

    // The default second wheel, in the same order and with the same strings as upstream.
    createDefaults: function () {
        return [
            {
                name: "此电脑",
                target: "explorer.exe",
                arguments: "shell:MyComputerFolder",
                iconPath: "shell:MyComputerFolder"
            },
            {
                name: "回收站",
                target: "explorer.exe",
                arguments: "shell:RecycleBinFolder",
                iconPath: "shell:RecycleBinFolder"
            },
            {
                name: "任务管理器",
                target: "taskmgr.exe",
                arguments: "",
                iconPath: "%SystemRoot%\\System32\\Taskmgr.exe"
            },
            {
                name: "控制面板",
                target: "control.exe",
                arguments: "",
                iconPath: "%SystemRoot%\\System32\\control.exe"
            },
            {
                name: "设置",
                target: "ms-settings:",
                arguments: "",
                iconPath: "%SystemRoot%\\ImmersiveControlPanel\\SystemSettings.exe"
            },
            {
                name: "终端",
                target: "cmd.exe",
                arguments: "",
                iconPath: "%SystemRoot%\\System32\\cmd.exe"
            },
            {
                name: "PowerShell",
                target: "powershell.exe",
                arguments: "",
                iconPath: "%SystemRoot%\\System32\\WindowsPowerShell\\v1.0\\powershell.exe"
            },
            {
                name: "设备管理器",
                target: "mmc.exe",
                arguments: "%SystemRoot%\\System32\\devmgmt.msc",
                iconPath: "%SystemRoot%\\System32\\devmgmt.msc"
            }
        ];
    },

    // Returns a new sanitised entry, or null when the source is null or has an empty target.
    // An empty name is derived from the target. All fields are trimmed and clipped.
    sanitizeEntry: function (source) {
        if (source == null) return null;
        var target = clip(source.target, ConfigLimits.WHEEL_SHORTCUT_TARGET_MAX_LENGTH);
        if (target.length === 0) return null;
        var name = clip(source.name, ConfigLimits.WHEEL_SHORTCUT_NAME_MAX_LENGTH);
        if (name.length === 0) name = deriveShortcutName(target);
        return {
            name: name,
            target: target,
            arguments: clip(source.arguments, ConfigLimits.WHEEL_SHORTCUT_ARGUMENTS_MAX_LENGTH),
            iconPath: clip(source.iconPath, ConfigLimits.WHEEL_SHORTCUT_ICON_PATH_MAX_LENGTH)
        };
    },

    // Validation messages are the exact upstream Chinese strings, in the same order.
    validateList: function (items) {
        var errors = [];
        if (items == null) {
            errors.push("系统快捷方式列表不能为空。");
            return errors;
        }
        if (items.length > ConfigLimits.WHEEL_SHORTCUT_MAX_COUNT) {
            errors.push("系统快捷方式最多 " + ConfigLimits.WHEEL_SHORTCUT_MAX_COUNT +
                " 个，当前 " + items.length + " 个。");
        }
        for (var i = 0; i < items.length; i++) {
            var item = items[i] == null ? {} : items[i];
            var number = i + 1;
            var name = trimDotNet(asString(item.name));
            var target = trimDotNet(asString(item.target));
            if (name.length === 0) {
                errors.push("第 " + number + " 个系统快捷方式缺少名称。");
            } else if (name.length > ConfigLimits.WHEEL_SHORTCUT_NAME_MAX_LENGTH) {
                errors.push("第 " + number + " 个系统快捷方式名称不能超过 " +
                    ConfigLimits.WHEEL_SHORTCUT_NAME_MAX_LENGTH + " 个字符。");
            }
            if (target.length === 0) {
                errors.push("第 " + number + " 个系统快捷方式缺少启动目标。");
            } else if (target.length > ConfigLimits.WHEEL_SHORTCUT_TARGET_MAX_LENGTH) {
                errors.push("第 " + number + " 个系统快捷方式启动目标不能超过 " +
                    ConfigLimits.WHEEL_SHORTCUT_TARGET_MAX_LENGTH + " 个字符。");
            }
            if (asString(item.arguments).length > ConfigLimits.WHEEL_SHORTCUT_ARGUMENTS_MAX_LENGTH) {
                errors.push("第 " + number + " 个系统快捷方式参数不能超过 " +
                    ConfigLimits.WHEEL_SHORTCUT_ARGUMENTS_MAX_LENGTH + " 个字符。");
            }
            if (asString(item.iconPath).length > ConfigLimits.WHEEL_SHORTCUT_ICON_PATH_MAX_LENGTH) {
                errors.push("第 " + number + " 个系统快捷方式图标路径不能超过 " +
                    ConfigLimits.WHEEL_SHORTCUT_ICON_PATH_MAX_LENGTH + " 个字符。");
            }
        }
        return errors;
    },

    // Ordinal field comparison; null entries are treated as empty like ListsEqual does.
    entryEquals: function (a, b) {
        var left = a == null ? {} : a;
        var right = b == null ? {} : b;
        return asString(left.name) === asString(right.name) &&
            asString(left.target) === asString(right.target) &&
            asString(left.arguments) === asString(right.arguments) &&
            asString(left.iconPath) === asString(right.iconPath);
    },

    listsEqual: function (a, b) {
        if (a === b) return true;
        if (a == null || b == null || a.length !== b.length) return false;
        for (var i = 0; i < a.length; i++) {
            if (!WheelShortcuts.entryEquals(a[i], b[i])) return false;
        }
        return true;
    },

    // Copies every non-null entry (null/undefined input gives []).
    cloneList: function (items) {
        var result = [];
        if (items == null) return result;
        for (var i = 0; i < items.length; i++) {
            if (items[i] != null) result.push(shortcutClone(items[i]));
        }
        return result;
    },

    cloneEntry: function (source) {
        return shortcutClone(source);
    },

    // Exposed for callers that need the name that SanitizeEntry would derive.
    deriveName: function (target) {
        return deriveShortcutName(trimDotNet(asString(target)));
    }
};

/* ---------------------------------------------------------------------------------------
 * Hotkeys - src/QuickWheel.Core/Hotkeys.cs
 * Read-only catalog of the 8 supported hold triggers.
 * ------------------------------------------------------------------------------------- */

function makeHotkeyOption(id, displayName, shortDescription, device) {
    var shortName = displayName;
    if (shortName.substring(0, 2) === "长按") shortName = trimDotNet(shortName.substring(2));
    return {
        id: id,
        displayName: displayName,
        shortDescription: shortDescription,
        device: device,
        shortName: shortName
    };
}

var Hotkeys = {
    DEFAULT_ID: "CapsLock",

    OPTIONS: [
        makeHotkeyOption("CapsLock", "长按 CapsLock",
            "按住 CapsLock 呼出，短按仍是大小写锁定", "Keyboard"),
        makeHotkeyOption("RightAlt", "长按右 Alt",
            "按住右 Alt 呼出", "Keyboard"),
        makeHotkeyOption("F8", "长按 F8",
            "按住 F8 呼出", "Keyboard"),
        makeHotkeyOption("F9", "长按 F9",
            "按住 F9 呼出", "Keyboard"),
        makeHotkeyOption("F10", "长按 F10",
            "按住 F10 呼出", "Keyboard"),
        makeHotkeyOption("MiddleMouse", "长按鼠标中键",
            "按住鼠标中键呼出，短按仍是中键单击", "Mouse"),
        makeHotkeyOption("XButton1", "长按鼠标侧键 1",
            "按住鼠标后退侧键呼出", "Mouse"),
        makeHotkeyOption("XButton2", "长按鼠标侧键 2",
            "按住鼠标前进侧键呼出", "Mouse")
    ],

    // Mirrors `bool TryGet(string? id, out HotkeyOption option)`: lookup is case-insensitive;
    // `option` is always present and falls back to OPTIONS[0] when not found.
    tryGet: function (id) {
        if (id != null) {
            var key = asString(id).toLowerCase();
            for (var i = 0; i < Hotkeys.OPTIONS.length; i++) {
                if (Hotkeys.OPTIONS[i].id.toLowerCase() === key) {
                    return { found: true, option: Hotkeys.OPTIONS[i] };
                }
            }
        }
        return { found: false, option: Hotkeys.OPTIONS[0] };
    },

    isSupported: function (id) {
        return Hotkeys.tryGet(id).found;
    },

    // Canonical option for a supported id, or null when unsupported (convenience helper).
    getOption: function (id) {
        var result = Hotkeys.tryGet(id);
        return result.found ? result.option : null;
    },

    // Unsupported/null ids fall back to the first option's display name, like upstream.
    getDisplayName: function (id) {
        return Hotkeys.tryGet(id).option.displayName;
    }
};

/* ---------------------------------------------------------------------------------------
 * WheelModes - src/QuickWheel.Core/WheelModes.cs
 * ------------------------------------------------------------------------------------- */

var WheelModes = {
    SCREEN_CENTER: "ScreenCenter",
    CURSOR_FOLLOW: "CursorFollow",
    DEFAULT: "ScreenCenter",
    ALL: ["ScreenCenter", "CursorFollow"],

    isSupported: function (mode) {
        if (typeof mode !== "string" || isNullOrWhiteSpace(mode)) return false;
        for (var i = 0; i < WheelModes.ALL.length; i++) {
            if (WheelModes.ALL[i].toLowerCase() === mode.toLowerCase()) return true;
        }
        return false;
    },

    // Unsupported, empty, null or whitespace-only modes fall back to SCREEN_CENTER; a
    // supported value in any case returns its canonical spelling.
    normalize: function (mode) {
        if (!WheelModes.isSupported(mode)) return WheelModes.DEFAULT;
        for (var i = 0; i < WheelModes.ALL.length; i++) {
            if (WheelModes.ALL[i].toLowerCase() === mode.toLowerCase()) return WheelModes.ALL[i];
        }
        return WheelModes.DEFAULT;
    }
};

/* ---------------------------------------------------------------------------------------
 * StartupModes - src/QuickWheel.Core/StartupModes.cs
 * ------------------------------------------------------------------------------------- */

var StartupModes = {
    NONE: "None",
    NORMAL: "Normal",
    ADMIN: "Admin",
    DEFAULT: "Normal",

    // Exact case-insensitive equality only; surrounding whitespace is NOT accepted here
    // (unlike WheelModes.isSupported, which rejects whitespace via IsNullOrWhiteSpace).
    isSupported: function (mode) {
        if (typeof mode !== "string") return false;
        var lower = mode.toLowerCase();
        return lower === "none" || lower === "normal" || lower === "admin";
    },

    // None and Admin are recognised case-insensitively; every other value (including
    // missing/unknown) becomes NORMAL.
    normalize: function (mode) {
        if (typeof mode === "string") {
            var lower = mode.toLowerCase();
            if (lower === "none") return StartupModes.NONE;
            if (lower === "admin") return StartupModes.ADMIN;
        }
        return StartupModes.NORMAL;
    },

    // Legacy migration: a non-blank stored mode is normalised; a missing mode keeps the
    // old AutoStart meaning (true -> Admin task, false -> None).
    resolve: function (mode, legacyAutoStart) {
        if (!isNullOrWhiteSpace(mode)) return StartupModes.normalize(mode);
        return legacyAutoStart ? StartupModes.ADMIN : StartupModes.NONE;
    }
};

/* ---------------------------------------------------------------------------------------
 * WheelSelection - pure helpers extracted from TriggerController.cs / WheelControl.cs
 *   BeginPointerCapture line 274 : maxRadiusPx = Math.Max(1, radiusDip * dpiScale)
 *   UpdateVectorSelection 385-388, UpdateCursorSelection 400-401 : deadZoneDip * dpiScale
 *   ApplySelection line 422      : atan2 angle, 0 when dx/dy are both zero
 *   SelectedIndex setter line 99 : out-of-range index becomes -1
 * ------------------------------------------------------------------------------------- */

var WheelSelection = {
    deadZonePx: function (deadZoneDip, dpiScale) {
        return deadZoneDip * dpiScale;
    },

    joystickMaxRadiusPx: function (radiusDip, dpiScale) {
        return Math.max(1.0, radiusDip * dpiScale);
    },

    // `vector` is any object with numeric x/y (normally a JoystickVector).
    indexFromVector: function (vector, itemCount, deadZonePx) {
        return WheelMath.getSelectionIndex(vector.x, vector.y, itemCount, deadZonePx);
    },

    indexFromPointer: function (dx, dy, itemCount, deadZonePx) {
        return WheelMath.getSelectionIndex(dx, dy, itemCount, deadZonePx);
    },

    angleDegrees: function (dx, dy) {
        if (dx === 0 && dy === 0) return 0;
        return WheelMath.normalizeAngle(Math.atan2(dy, dx) * 180.0 / Math.PI);
    },

    normalizeIndex: function (index, itemCount) {
        return index >= 0 && index < itemCount ? index : -1;
    }
};

/* ---------------------------------------------------------------------------------------
 * WheelLayout - pure render geometry constants extracted from WheelControl.cs (lines
 * 256-264, 278-279, 421 and 493-499) and WheelWindow.xaml.cs (open/switch animation
 * timings, lines 181-186 and 211-218). This is an optional convenience for the QML
 * renderer; selection behaviour itself only depends on WheelMath / WheelMotion.
 * ------------------------------------------------------------------------------------- */

var WheelLayout = {
    OPEN_DURATION_MS: 135,
    PAGE_SWITCH_DURATION_MS: 95,
    PAGE_SWITCH_FROM_PROGRESS: 0.94,
    MIN_RADIUS_DIP: 80,
    MIN_DEAD_ZONE_DIP: 16,
    ICON_RADIUS_FRACTION: 0.53,
    TILE_SIZE_FRACTION: 0.60,
    TILE_SIZE_MIN_DIP: 20.0,
    TILE_SIZE_MAX_DIP: 76.0,
    IMAGE_INSET_FRACTION: 0.14,
    TILE_RADIUS_FRACTION: 0.295,
    SELECTION_BLEND_BASE: 0.62,
    SELECTION_BLEND_GAIN: 0.38,
    INNER_EDGE_GAP_DIP: 70.0,
    INNER_EDGE_MIN_DIP: 20.0,

    // Derived values from WheelControl.OnRender / DrawItems for the given wheel geometry.
    // outerRadius mirrors the Radius setter (min 80); innerRadius mirrors the render
    // clamp `Math.Clamp(DeadZone, 16, Math.Max(20, outer - 70))`. itemCount may be 0.
    compute: function (radiusDip, deadZoneDip, itemCount) {
        var outer = Math.max(WheelLayout.MIN_RADIUS_DIP, radiusDip);
        var inner = clampNumber(deadZoneDip, WheelLayout.MIN_DEAD_ZONE_DIP,
            Math.max(WheelLayout.INNER_EDGE_MIN_DIP, outer - WheelLayout.INNER_EDGE_GAP_DIP));
        var thickness = outer - inner;
        var iconRadius = inner + thickness * WheelLayout.ICON_RADIUS_FRACTION;
        var count = itemCount > 0 ? itemCount : 0;
        var chordAtIcon = count === 0 ? 0
            : (count === 1 ? iconRadius * 2
                : 2 * iconRadius * Math.sin(Math.PI / count));
        var tileSize = clampNumber(chordAtIcon * WheelLayout.TILE_SIZE_FRACTION,
            WheelLayout.TILE_SIZE_MIN_DIP, WheelLayout.TILE_SIZE_MAX_DIP);
        return {
            outerRadius: outer,
            innerRadius: inner,
            thickness: thickness,
            iconRadius: iconRadius,
            chordAtIcon: chordAtIcon,
            tileSize: tileSize,
            imageInset: tileSize * WheelLayout.IMAGE_INSET_FRACTION,
            tileRadius: tileSize * WheelLayout.TILE_RADIUS_FRACTION
        };
    },

    // WheelControl.DrawSectors line 421: selection fill opacity blend.
    selectionBlend: function (progress) {
        return WheelLayout.SELECTION_BLEND_BASE +
            WheelLayout.SELECTION_BLEND_GAIN * WheelMotion.easeOutCubic(progress);
    },

    // WheelControl.SelectionProgress lines 256-264.
    selectionProgress: function (elapsedSeconds) {
        return WheelMotion.clamp01(elapsedSeconds / WheelMotion.SELECTION_DURATION_SECONDS);
    }
};

/* ---------------------------------------------------------------------------------------
 * Page models are owned by the wheel shell layer, not by this module.
 *
 *   Page contract (lead-confirmed):
 *     { id: "taskbar" | "shortcuts" | ..., title,
 *       items: [{ id, label, icon, kind, subtitle?, badge? }] }
 *     taskbar items: kind "taskbar-app";  shortcut items: kind "shortcut".
 *   Builders: TaskbarModel.buildPage() and ShortcutStore.buildPage().
 *
 * Upstream QuickWheel's internal WheelPageFactory used different keys
 * ("taskbar-apps"/"system-shortcuts") and a different item shape ({ displayName, icon,
 * app|shortcut }). That model is intentionally NOT ported or exported here: feeding it to
 * QuickWheelWindow.qml would not render. This module contributes only the page-cycling
 * algorithm (WheelPageCycle.next) used by the shell.
 * ------------------------------------------------------------------------------------- */

/* ---------------------------------------------------------------------------------------
 * CommonJS entry point (ignored by QML, where `module` is undefined).
 * ------------------------------------------------------------------------------------- */

if (typeof module !== "undefined" && module.exports) {
    module.exports = {
        ConfigLimits: ConfigLimits,
        AppDefaults: AppDefaults,
        WheelMath: WheelMath,
        WheelMotion: WheelMotion,
        WheelPageCycle: WheelPageCycle,
        JoystickVector: JoystickVector,
        WheelShortcuts: WheelShortcuts,
        Hotkeys: Hotkeys,
        WheelModes: WheelModes,
        StartupModes: StartupModes,
        WheelSelection: WheelSelection,
        WheelLayout: WheelLayout,
        angularDifference: angularDifference
    };
}
