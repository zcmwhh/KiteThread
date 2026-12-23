/*
 * Node tests for desktop/app/qml/wheel/WheelCore.js.
 *
 * Run with the workspace's bundled Node 22 (Node 18+ works too, no npm dependencies):
 *   .tools/node-v22.14.0-win-x64/node.exe --test desktop/app/tests/wheel-core.test.cjs
 *
 * The assertions mirror the relevant tests in QuickWheel's
 * tests/QuickWheel.Core.Tests/Program.cs (wheel geometry, motion, joystick, page cycle,
 * hotkeys, shortcuts, modes and startup migration), plus the pure selection / layout
 * helpers taken from TriggerController.cs and WheelControl.cs.
 */

const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const W = require("../qml/wheel/WheelCore.js");

function assertClose(actual, expected, tolerance, message) {
    assert.ok(Math.abs(actual - expected) <= tolerance,
        message + ": expected " + expected + ", got " + actual);
}

function angularDifference(a, b) {
    const difference = Math.abs(W.WheelMath.normalizeAngle(a) - W.WheelMath.normalizeAngle(b));
    return Math.min(difference, 360.0 - difference);
}

/* ------------------------------------------------------------------------------------
 * Module shape and constants
 * ---------------------------------------------------------------------------------- */

test("module loads without CommonJS (QML script style) and exports the library", () => {
    const source = fs.readFileSync(path.join(__dirname, "..", "qml", "wheel", "WheelCore.js"), "utf8");
    const context = vm.createContext({});
    vm.runInContext(source, context, { filename: "WheelCore.js" });

    assert.equal(vm.runInContext("typeof module", context), "undefined");
    assert.equal(typeof context.WheelMath.getSelectionIndex, "function");
    assert.equal(typeof context.WheelMotion.iconScale, "function");
    assert.equal(typeof context.WheelShortcuts.createDefaults, "function");
    assert.equal(typeof context.JoystickVector, "function");
    assert.equal(context.WheelPageCycle.next(2, 3), 0);
    assert.equal(context.WheelMath.getSelectionIndex(0, -100, 4, 20), 0);

    const joystick = new context.JoystickVector(240);
    assert.equal(joystick.add(30, 0), true);
    assert.equal(joystick.x, 30);
    assert.equal(joystick.magnitude, 30);

    for (const name of [
        "ConfigLimits", "AppDefaults", "WheelMath", "WheelMotion", "WheelPageCycle",
        "JoystickVector", "WheelShortcuts", "Hotkeys", "WheelModes", "StartupModes",
        "WheelSelection", "WheelLayout", "angularDifference"
    ]) {
        assert.ok(name in W, "module exports " + name);
    }
    assert.equal("WheelPages" in W, false,
        "page models belong to TaskbarModel.js / ShortcutStore.js (lead-confirmed contract)");
});

test("defaults and limits match QuickWheel AppConfig/ConfigLimits", () => {
    assert.deepEqual(W.ConfigLimits, {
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
    });
    assert.deepEqual(W.AppDefaults, {
        SCHEMA_VERSION: 2,
        HOTKEY: "CapsLock",
        HOLD_THRESHOLD_MS: 280,
        DEAD_ZONE_DIP: 64,
        WHEEL_RADIUS_DIP: 252,
        WHEEL_MODE: "ScreenCenter",
        AUTO_START: true,
        STARTUP_MODE: "Normal"
    });
    assert.equal(W.WheelMotion.SELECTION_DURATION_SECONDS, 0.34);
    assert.equal(W.WheelMotion.ICON_SCALE_GAIN, 0.085);
    assert.equal(W.WheelMotion.ICON_LIFT_DIP, 3.0);
    assert.equal(W.WheelMotion.GLOW_OPACITY, 0.55);
    assert.equal(W.WheelMotion.RIPPLE_EXTRA_DIP, 18.0);
    assert.equal(W.WheelMotion.RIPPLE_MAX_OPACITY, 0.38);
});

/* ------------------------------------------------------------------------------------
 * WheelMath (mirrors Program.cs wheel_sectors_are_evenly_distributed etc.)
 * ---------------------------------------------------------------------------------- */

test("wheel_sectors_are_evenly_distributed", () => {
    for (let count = 1; count <= 24; count++) {
        const expectedSweep = 360.0 / count;
        const centers = new Set();
        for (let index = 0; index < count; index++) {
            const sector = W.WheelMath.getSector(index, count);
            assertClose(sector.sweepDegrees, expectedSweep, 1e-9, "sweep n=" + count + " i=" + index);
            const expectedCenter = W.WheelMath.normalizeAngle(-90 + index * expectedSweep);
            assertClose(sector.centerDegrees, expectedCenter, 1e-9, "center n=" + count + " i=" + index);
            assertClose(
                W.WheelMath.normalizeAngle(sector.startDegrees + sector.sweepDegrees / 2.0),
                sector.centerDegrees,
                1e-9,
                "half-step n=" + count + " i=" + index
            );
            centers.add(Math.round(sector.centerDegrees * 1e6));
        }
        assert.equal(centers.size, count, "duplicate sector centers for n=" + count);
        assertClose(W.WheelMath.getSector(0, count).centerDegrees, 270.0, 1e-9, "first item at top");
    }
});

test("wheel_math_rejects_invalid_sector_arguments_and_handles_single_item", () => {
    assert.throws(() => W.WheelMath.getSector(0, 0), RangeError);
    assert.throws(() => W.WheelMath.getSector(0, -1), RangeError);
    assert.throws(() => W.WheelMath.getSector(-1, 4), RangeError);
    assert.throws(() => W.WheelMath.getSector(4, 4), RangeError);
    assert.deepEqual(W.WheelMath.getSeparatorAngles(0), []);
    assert.deepEqual(W.WheelMath.getSeparatorAngles(1), []);
    const single = W.WheelMath.getSector(0, 1);
    assert.equal(single.centerDegrees, 270);
    assert.equal(single.startDegrees, 90);
    assert.equal(single.sweepDegrees, 360);
    assert.equal(W.WheelMath.getDistance(3, 4), 5);
});

test("normalize_angle_handles_negative_and_non_finite_values", () => {
    assert.equal(W.WheelMath.normalizeAngle(0), 0);
    assert.equal(W.WheelMath.normalizeAngle(360), 0);
    assert.equal(W.WheelMath.normalizeAngle(450), 90);
    assert.equal(W.WheelMath.normalizeAngle(-90), 270);
    assert.equal(W.WheelMath.normalizeAngle(-450), 270);
    assert.equal(W.WheelMath.normalizeAngle(720.5), 0.5);
    assert.equal(W.WheelMath.normalizeAngle(NaN), 0);
    assert.equal(W.WheelMath.normalizeAngle(Infinity), 0);
    assert.equal(W.WheelMath.normalizeAngle(-Infinity), 0);
    assert.equal(W.WheelMath.normalizeAngle(undefined), 0);
    assert.equal(W.angularDifference(350, 10), 20);
    assert.equal(W.angularDifference(-90, 270), 0);
});

test("wheel_separators_match_sector_boundaries", () => {
    for (let count = 2; count <= 24; count++) {
        const boundaries = W.WheelMath.getSeparatorAngles(count);
        assert.equal(boundaries.length, count, "separator count n=" + count);
        const step = 360.0 / count;
        for (let index = 0; index < count; index++) {
            const sector = W.WheelMath.getSector(index, count);
            const end = W.WheelMath.normalizeAngle(sector.startDegrees + sector.sweepDegrees);
            const nextStart = W.WheelMath.getSector((index + 1) % count, count).startDegrees;
            assertClose(end, nextStart, 1e-9, "adjacent sector boundary n=" + count + " i=" + index);
            assert.ok(boundaries.some((b) => angularDifference(b, sector.startDegrees) < 1e-7),
                "missing divider at sector start n=" + count + " i=" + index);
        }
        for (let index = 1; index < count; index++) {
            assertClose(
                W.WheelMath.normalizeAngle(boundaries[index] - boundaries[index - 1]),
                step,
                1e-9,
                "divider spacing n=" + count
            );
        }
    }
    assert.equal(W.WheelMath.getSeparatorAngles(1).length, 0, "one app has no divider");
    assert.equal(W.WheelMath.getSeparatorAngles(0).length, 0, "zero apps has no divider");
});

test("dead_zone_has_no_selection", () => {
    for (let count = 1; count <= 12; count++) {
        const deadZone = 64.0;
        for (let angle = 0; angle < 360; angle += 23) {
            const radians = angle * Math.PI / 180.0;
            const inside = deadZone - 0.5;
            assert.equal(
                W.WheelMath.getSelectionIndex(Math.cos(radians) * inside, Math.sin(radians) * inside, count, deadZone),
                -1,
                "inside dead zone selected for n=" + count + ", angle=" + angle
            );
        }
        const justOutside = deadZone + 0.01;
        const top = W.WheelMath.getSelectionIndex(0, -justOutside, count, deadZone);
        assert.equal(top, 0, "just outside top dead zone selects index 0 for n=" + count);
    }
    assert.equal(W.WheelMath.getSelectionIndex(10, 10, 0, 10), -1, "no apps => no selection");
    assert.equal(W.WheelMath.getSelectionIndex(NaN, 0, 4, 10), -1, "NaN => no selection");
    assert.equal(W.WheelMath.getSelectionIndex(0, Infinity, 4, 10), -1, "Infinity => no selection");
    assert.equal(W.WheelMath.getSelectionIndex(100, 0, 4, NaN), -1, "NaN dead zone => no selection");
    assert.equal(W.WheelMath.getSelectionIndex(100, 0, 4, Infinity), -1, "infinite dead zone => no selection");
    assert.equal(W.WheelMath.getSelectionIndex(100, 0, 4, -1), -1, "negative dead zone => no selection");
    // One item: still respects the dead zone and the boundary is inclusive of selection.
    assert.equal(W.WheelMath.getSelectionIndex(0, -63, 1, 64), -1);
    assert.equal(W.WheelMath.getSelectionIndex(0, -64, 1, 64), 0);
    assert.equal(W.WheelMath.getSelectionIndex(0, 0, 1, 0), 0);
});

test("cardinal_and_clockwise_angle_mapping", () => {
    assert.equal(W.WheelMath.getSelectionIndex(0, -100, 4, 20), 0, "top is first item");
    assert.equal(W.WheelMath.getSelectionIndex(100, 0, 4, 20), 1, "right is second item");
    assert.equal(W.WheelMath.getSelectionIndex(0, 100, 4, 20), 2, "bottom is third item");
    assert.equal(W.WheelMath.getSelectionIndex(-100, 0, 4, 20), 3, "left is fourth item");
    assert.equal(W.WheelMath.getSelectionIndex(100, 0, 10, 20), 3,
        "10 items: east is a divider and belongs to the next clockwise sector");
    assert.equal(W.WheelMath.getSelectionIndex(0, -100, 10, 20), 0, "10 items: north points to top item");

    // N=4: top(-90), right(0), bottom(90), left(180); boundaries run at -45, 45, 135, 225.
    for (const [boundaryDegrees, expected] of [[-45.0, 1], [45.0, 2], [135.0, 3], [225.0, 0], [315.0, 1]]) {
        const radians = boundaryDegrees * Math.PI / 180.0;
        const actual = W.WheelMath.getSelectionIndex(
            Math.cos(radians) * 100, Math.sin(radians) * 100, 4, 20
        );
        assert.equal(actual, expected,
            "boundary " + boundaryDegrees + " should belong to next clockwise sector " + expected);
    }
});

test("every_degree_maps_to_one_sector", () => {
    for (let count = 2; count <= 18; count++) {
        const sweep = 360.0 / count;
        const firstBoundary = W.WheelMath.normalizeAngle(-90 - sweep / 2.0);
        const seen = new Array(count).fill(false);
        for (let tenth = 0; tenth < 3600; tenth++) {
            const angle = tenth / 10.0;
            const radians = angle * Math.PI / 180.0;
            const index = W.WheelMath.getSelectionIndex(
                Math.cos(radians) * 100, Math.sin(radians) * 100, count, 30
            );
            const offset = W.WheelMath.normalizeAngle(angle - firstBoundary);
            const expected = Math.min(count - 1, Math.max(0, Math.floor(offset / sweep)));
            assert.equal(index, expected,
                "angle " + angle + " n=" + count + ": expected " + expected + ", got " + index);
            assert.ok(index >= 0 && index < count, "index out of range");
            seen[index] = true;
        }
        assert.ok(seen.every(Boolean), "not every sector reachable for n=" + count);
    }
});

/* ------------------------------------------------------------------------------------
 * WheelMotion
 * ---------------------------------------------------------------------------------- */

test("selection_motion_spring_scale_lift_glow_and_ripple", () => {
    assertClose(W.WheelMotion.iconScale(0), 1.0, 1e-12, "icon scale starts at base size");
    assertClose(W.WheelMotion.iconScale(1), 1.0 + W.WheelMotion.ICON_SCALE_GAIN, 1e-12,
        "icon scale settles at the selected size");
    assert.ok(W.WheelMotion.iconScale(0.55) > W.WheelMotion.iconScale(1) + 0.001,
        "spring overshoots before settling");
    assertClose(W.WheelMotion.iconLift(0), 0.0, 1e-12, "lift starts at zero");
    assertClose(W.WheelMotion.iconLift(1), W.WheelMotion.ICON_LIFT_DIP, 1e-12,
        "lift settles at the configured dip");
    assertClose(W.WheelMotion.glowAlpha(0), 0.0, 1e-12, "glow starts hidden");
    assertClose(W.WheelMotion.glowAlpha(1), W.WheelMotion.GLOW_OPACITY, 1e-12,
        "glow settles at the configured opacity");
    assertClose(W.WheelMotion.rippleAlpha(0), W.WheelMotion.RIPPLE_MAX_OPACITY, 1e-12,
        "ripple starts visible");
    assertClose(W.WheelMotion.rippleAlpha(1), 0.0, 1e-12, "ripple ends completely faded");
    assertClose(W.WheelMotion.rippleRadius(0, 20), 20.0, 1e-12, "ripple begins at its base radius");
    assertClose(W.WheelMotion.rippleRadius(1, 20), 20.0 + W.WheelMotion.RIPPLE_EXTRA_DIP, 1e-12,
        "ripple expands by the configured distance");
    assertClose(W.WheelMotion.clamp01(NaN), 0.0, 1e-12, "non-finite progress clamps to zero");
    assertClose(W.WheelMotion.clamp01(Infinity), 0.0, 1e-12, "infinite progress clamps to zero");
    assertClose(W.WheelMotion.clamp01(-Infinity), 0.0, 1e-12, "negative infinite progress clamps to zero");

    assertClose(W.WheelMotion.clamp01(-0.5), 0.0, 1e-12, "progress below zero clamps to zero");
    assertClose(W.WheelMotion.clamp01(1.5), 1.0, 1e-12, "progress above one clamps to one");
    assertClose(W.WheelMotion.easeOutCubic(0), 0.0, 1e-12, "ease starts at zero");
    assertClose(W.WheelMotion.easeOutCubic(0.5), 0.875, 1e-12, "ease midpoint");
    assertClose(W.WheelMotion.easeOutCubic(1), 1.0, 1e-12, "ease ends at one");
    assertClose(W.WheelMotion.springBack(0), 0.0, 1e-12, "spring starts at zero");
    assertClose(W.WheelMotion.springBack(1), 1.0, 1e-12, "spring ends at one");
    assert.ok(W.WheelMotion.springBack(0.55) > 1.0, "spring overshoots at 0.55");
    assert.ok(W.WheelMotion.rippleAlpha(0.999999) >= 0, "ripple alpha never negative");
    assert.equal(W.WheelMotion.rippleAlpha(1.0), 0, "ripple is fully transparent at 1");
});

/* ------------------------------------------------------------------------------------
 * JoystickVector
 * ---------------------------------------------------------------------------------- */

test("joystick_initial_state_validation_and_reset", () => {
    const joystick = new W.JoystickVector(240);
    assertClose(joystick.x, 0, 1e-12, "initial x");
    assertClose(joystick.y, 0, 1e-12, "initial y");
    assertClose(joystick.magnitude, 0, 1e-12, "initial magnitude");
    assertClose(joystick.maxRadiusPx, 240, 1e-12, "max radius stored");
    assert.equal(joystick.add(0, 0), false, "zero delta reports no change");
    assertClose(joystick.magnitude, 0, 1e-12, "zero delta keeps the position at the origin");

    assert.equal(joystick.add(80, 0), true, "non-zero delta reports a change");
    assertClose(joystick.x, 80, 1e-9, "x after add");
    joystick.reset();
    assertClose(joystick.x, 0, 1e-12, "x reset to zero");
    assertClose(joystick.y, 0, 1e-12, "y reset to zero");
    assertClose(joystick.magnitude, 0, 1e-12, "magnitude reset to zero");

    for (const invalid of [0.0, -1.0, -240.0, NaN, Infinity, -Infinity, undefined, "240"]) {
        assert.throws(() => new W.JoystickVector(invalid), RangeError,
            "max radius " + String(invalid) + " must throw like ArgumentOutOfRangeException");
    }
});

test("joystick_dead_zone_and_direction_selection", () => {
    const deadZone = 64;
    const count = 8;

    const inside = new W.JoystickVector(240);
    inside.add(40, 0);
    assert.equal(W.WheelMath.getSelectionIndex(inside.x, inside.y, count, deadZone), -1,
        "40px right stays inside the dead zone");
    inside.reset();
    inside.add(0, -40);
    assert.equal(W.WheelMath.getSelectionIndex(inside.x, inside.y, count, deadZone), -1,
        "40px up stays inside the dead zone");

    const justOutside = new W.JoystickVector(240);
    justOutside.add(0, -65);
    assert.equal(W.WheelMath.getSelectionIndex(justOutside.x, justOutside.y, count, deadZone), 0,
        "just past the dead zone upwards selects the top sector");

    const expected = [0, 1, 2, 3, 4, 5, 6, 7];
    for (let i = 0; i < count; i++) {
        const radians = (-90 + i * 360.0 / count) * Math.PI / 180.0;
        const joystick = new W.JoystickVector(240);
        joystick.add(Math.round(Math.cos(radians) * 100), Math.round(Math.sin(radians) * 100));
        const index = W.WheelMath.getSelectionIndex(joystick.x, joystick.y, count, deadZone);
        assert.equal(index, expected[i],
            "direction " + i + " should select sector " + expected[i] + ", got " + index);
    }
});

test("joystick_accumulates_and_holds_without_decay", async () => {
    const joystick = new W.JoystickVector(300);
    assert.equal(joystick.add(30, 0), true, "first add");
    assert.equal(joystick.add(30, 0), true, "second add");
    assert.equal(joystick.add(30, 0), true, "third add");
    assertClose(joystick.x, 90, 1e-9, "x accumulates across adds");
    assertClose(joystick.y, 0, 1e-9, "y unchanged by horizontal adds");
    assertClose(joystick.magnitude, 90, 1e-9, "magnitude accumulates");

    joystick.add(0, 40);
    assertClose(joystick.x, 90, 1e-9, "x kept after a vertical add");
    assertClose(joystick.y, 40, 1e-9, "y accumulates");
    assertClose(joystick.magnitude, Math.sqrt(90 * 90 + 40 * 40), 1e-9, "combined magnitude");

    const x = joystick.x;
    const y = joystick.y;
    await new Promise((resolve) => setTimeout(resolve, 30)); // holding must not auto-centre or decay
    assertClose(joystick.x, x, 0, "position holds without add (x)");
    assertClose(joystick.y, y, 0, "position holds without add (y)");
    assertClose(joystick.magnitude, Math.sqrt(x * x + y * y), 0,
        "holding keeps the magnitude, no auto-centre");
});

test("joystick_clamps_at_radius_and_keeps_direction", () => {
    const joystick = new W.JoystickVector(240);
    for (let i = 0; i < 400; i++) {
        assert.equal(joystick.add(50, 0), true, "rightward add " + i + " reports a change");
    }
    assertClose(joystick.magnitude, 240, 1e-9, "rightward saturation hits exactly the radius");
    assert.ok(joystick.x > 0 && Math.abs(joystick.y) < 1e-9, "still pointing right after saturation");
    assert.equal(W.WheelMath.getSelectionIndex(joystick.x, joystick.y, 8, 64), 2,
        "saturated right selects the right sector");

    const before = joystick.magnitude;
    joystick.add(50, 0);
    assertClose(joystick.magnitude, before, 1e-12, "further push does not grow past the radius");

    const diagonal = new W.JoystickVector(240);
    diagonal.add(1000000, -1000000);
    assertClose(diagonal.magnitude, 240, 1e-9, "diagonal oversize clamps to the radius");
    assert.ok(diagonal.x > 0 && diagonal.y < 0, "diagonal keeps its direction");
    assertClose(Math.abs(diagonal.x), Math.abs(diagonal.y), 1e-9, "diagonal stays at 45 degrees");
});

test("joystick_pull_back_and_reverse_direction", () => {
    const joystick = new W.JoystickVector(240);
    for (let i = 0; i < 20; i++) joystick.add(50, 0);
    assert.equal(W.WheelMath.getSelectionIndex(joystick.x, joystick.y, 8, 64), 2,
        "pushed right selects the right sector");
    assertClose(joystick.magnitude, 240, 1e-9, "pushed to the right rim");

    joystick.add(-50, 0); // 190
    assertClose(joystick.magnitude, 190, 1e-9, "pulling back reduces the magnitude");
    assert.ok(joystick.magnitude < 240, "magnitude strictly decreases while pulling back");

    joystick.add(-50, 0); // 140
    joystick.add(-50, 0); // 90
    joystick.add(-50, 0); // 40 -> back near the origin, inside the dead zone
    assert.ok(Math.abs(joystick.x) < 64 && Math.abs(joystick.y) < 64, "back near the origin");
    assert.equal(W.WheelMath.getSelectionIndex(joystick.x, joystick.y, 8, 64), -1,
        "near the centre clears the selection");

    joystick.add(-50, 0); // -10
    assert.equal(W.WheelMath.getSelectionIndex(joystick.x, joystick.y, 8, 64), -1,
        "still inside the dead zone just left of centre");
    joystick.add(-50, 0); // -60
    assert.equal(W.WheelMath.getSelectionIndex(joystick.x, joystick.y, 8, 64), -1,
        "-60 is still inside the dead zone");
    joystick.add(-50, 0); // -110
    assert.equal(W.WheelMath.getSelectionIndex(joystick.x, joystick.y, 8, 64), 6,
        "pushing left now selects the left sector, not stuck on the right");
});

test("joystick_all_sector_directions_reachable_without_debounce", () => {
    const count = 8;
    const deadZone = 64;
    const joystick = new W.JoystickVector(240);
    const radius = 0.8 * joystick.maxRadiusPx;
    for (let i = 0; i < count; i++) {
        const radians = (-90 + i * 360.0 / count) * Math.PI / 180.0;
        const targetX = Math.cos(radians) * radius;
        const targetY = Math.sin(radians) * radius;
        const dx = Math.round(targetX - joystick.x);
        const dy = Math.round(targetY - joystick.y);
        joystick.add(dx, dy);
        assert.ok(joystick.magnitude <= joystick.maxRadiusPx + 1e-9,
            "direction " + i + " stays within the radius");
        const index = W.WheelMath.getSelectionIndex(joystick.x, joystick.y, count, deadZone);
        assert.equal(index, i, "direction " + i + " selects sector " + i + " immediately, got " + index);
    }
});

test("joystick_extreme_input_stays_finite_and_clamped", () => {
    const joystick = new W.JoystickVector(240);
    assert.equal(joystick.add(2147483647, 2147483647), true, "extreme add reports a change");
    assert.ok(Number.isFinite(joystick.x) && Number.isFinite(joystick.y),
        "extreme add keeps finite coordinates");
    assert.ok(Number.isFinite(joystick.magnitude), "extreme add keeps a finite magnitude");
    assertClose(joystick.magnitude, 240, 1e-6, "extreme add clamps to the radius");
    assert.ok(joystick.x > 0 && joystick.y > 0, "extreme diagonal keeps its quadrant");
});

/* ------------------------------------------------------------------------------------
 * WheelPageCycle
 * ---------------------------------------------------------------------------------- */

test("wheel_page_cycle_wraps_and_clamps", () => {
    assert.equal(W.WheelPageCycle.next(0, 0), -1, "no pages -> -1");
    assert.equal(W.WheelPageCycle.next(5, 0), -1, "no pages ignores current index");
    assert.equal(W.WheelPageCycle.next(5, -3), -1, "negative page count -> -1");
    assert.equal(W.WheelPageCycle.next(0, 1), 0);
    assert.equal(W.WheelPageCycle.next(7, 1), 0, "a single page stays at 0");
    assert.equal(W.WheelPageCycle.next(0, 3), 1, "0 -> 1");
    assert.equal(W.WheelPageCycle.next(1, 3), 2, "1 -> 2");
    assert.equal(W.WheelPageCycle.next(2, 3), 0, "2 -> 0 (wrap)");
    assert.equal(W.WheelPageCycle.next(-5, 3), 1, "negative current clamps to 0 then advances to 1");
    assert.equal(W.WheelPageCycle.next(10, 3), 0, "oversized current clamps to 2 then wraps to 0");
    assert.equal(W.WheelPageCycle.next(2147483647, 3), 0, "extreme current index is safe");
    assert.equal(W.WheelPageCycle.next(-2147483648, 3), 1, "extreme negative index is safe");
});

/* ------------------------------------------------------------------------------------
 * Hotkeys
 * ---------------------------------------------------------------------------------- */

test("hotkey_catalog_is_consistent", () => {
    const options = W.Hotkeys.OPTIONS;
    assert.ok(options.length >= 6, "expected a useful set of trigger choices");
    assert.equal(options.length, 8, "exactly the 8 curated triggers");
    const idsLower = options.map((o) => o.id.toLowerCase());
    assert.equal(new Set(idsLower).size, options.length, "hotkey ids must be unique");
    assert.deepEqual(options.map((o) => o.id), [
        "CapsLock", "RightAlt", "F8", "F9", "F10", "MiddleMouse", "XButton1", "XButton2"
    ]);
    assert.equal(W.Hotkeys.DEFAULT_ID, "CapsLock");
    assert.ok(W.Hotkeys.isSupported("CapsLock") && W.Hotkeys.isSupported("MiddleMouse") &&
        W.Hotkeys.isSupported("RightAlt"), "expected trigger ids");
    assert.ok(!W.Hotkeys.isSupported("Alt+Q") && !W.Hotkeys.isSupported(""),
        "unsupported trigger rejected");
    assert.ok(!W.Hotkeys.isSupported(null) && !W.Hotkeys.isSupported(undefined),
        "null trigger rejected");
    assert.equal(W.Hotkeys.getDisplayName("CapsLock"), "长按 CapsLock", "display name");
    assert.equal(W.Hotkeys.getDisplayName("bogus"), "长按 CapsLock", "display name falls back");
    assert.equal(options[0].shortName, "CapsLock", "short name strips 长按");
    assert.equal(options.find((o) => o.id === "MiddleMouse").device, "Mouse", "mouse device kind");
    assert.equal(options.find((o) => o.id === "F8").device, "Keyboard", "keyboard device kind");
    assert.equal(options.find((o) => o.id === "MiddleMouse").shortName, "鼠标中键");
    assert.equal(options.find((o) => o.id === "XButton1").device, "Mouse");

    const lookup = W.Hotkeys.tryGet("capslock");
    assert.equal(lookup.found, true, "case-insensitive lookup finds CapsLock");
    assert.equal(lookup.option.id, "CapsLock", "case-insensitive lookup canonicalizes");
    const missing = W.Hotkeys.tryGet("does-not-exist");
    assert.equal(missing.found, false);
    assert.equal(missing.option.id, "CapsLock", "TryGet out-option falls back to the first option");
    assert.equal(W.Hotkeys.getOption("capslock").id, "CapsLock");
    assert.equal(W.Hotkeys.getOption("does-not-exist"), null);

    assert.deepEqual(options[0], {
        id: "CapsLock",
        displayName: "长按 CapsLock",
        shortDescription: "按住 CapsLock 呼出，短按仍是大小写锁定",
        device: "Keyboard",
        shortName: "CapsLock"
    });
    assert.deepEqual(options.map((o) => o.displayName), [
        "长按 CapsLock", "长按右 Alt", "长按 F8", "长按 F9", "长按 F10",
        "长按鼠标中键", "长按鼠标侧键 1", "长按鼠标侧键 2"
    ]);
});

/* ------------------------------------------------------------------------------------
 * WheelShortcuts
 * ---------------------------------------------------------------------------------- */

test("wheel_shortcuts_defaults_contain_user_confirmed_entries", () => {
    const items = W.WheelShortcuts.createDefaults();
    assert.equal(items.length, 8, "expected 8 default shortcuts");
    assert.equal(items.length, W.WheelShortcuts.DEFAULT_COUNT);
    const names = items.map((i) => i.name);
    for (const expected of [
        "此电脑", "回收站", "任务管理器", "控制面板", "设置", "终端", "PowerShell", "设备管理器"
    ]) {
        assert.ok(names.includes(expected), "missing default shortcut " + expected);
    }
    assert.equal(new Set(names).size, names.length, "default shortcut names are unique");
    assert.ok(items.every((i) => i.target.trim().length > 0), "every default has a non-empty target");

    // Full golden copy of WheelShortcuts.CreateDefaults(), including arguments and icon paths.
    assert.deepEqual(items, [
        { name: "此电脑", target: "explorer.exe", arguments: "shell:MyComputerFolder", iconPath: "shell:MyComputerFolder" },
        { name: "回收站", target: "explorer.exe", arguments: "shell:RecycleBinFolder", iconPath: "shell:RecycleBinFolder" },
        { name: "任务管理器", target: "taskmgr.exe", arguments: "", iconPath: "%SystemRoot%\\System32\\Taskmgr.exe" },
        { name: "控制面板", target: "control.exe", arguments: "", iconPath: "%SystemRoot%\\System32\\control.exe" },
        { name: "设置", target: "ms-settings:", arguments: "", iconPath: "%SystemRoot%\\ImmersiveControlPanel\\SystemSettings.exe" },
        { name: "终端", target: "cmd.exe", arguments: "", iconPath: "%SystemRoot%\\System32\\cmd.exe" },
        { name: "PowerShell", target: "powershell.exe", arguments: "", iconPath: "%SystemRoot%\\System32\\WindowsPowerShell\\v1.0\\powershell.exe" },
        { name: "设备管理器", target: "mmc.exe", arguments: "%SystemRoot%\\System32\\devmgmt.msc", iconPath: "%SystemRoot%\\System32\\devmgmt.msc" }
    ]);

    assert.deepEqual(W.WheelShortcuts.validateList(items), [], "defaults validate cleanly");

    const second = W.WheelShortcuts.createDefaults();
    assert.notEqual(items[0], second[0], "createDefaults returns fresh objects");
    items[0].name = "changed";
    assert.equal(W.WheelShortcuts.createDefaults()[0].name, "此电脑", "defaults are not shared state");
});

test("wheel_shortcuts_sanitize_entry_trims_and_repairs", () => {
    const source = {
        name: "  记事本  ",
        target: "  notepad.exe  ",
        arguments: "  -a  ",
        iconPath: "  icon  "
    };
    const trimmed = W.WheelShortcuts.sanitizeEntry(source);
    assert.ok(trimmed !== null, "valid entry sanitizes to a new entry");
    assert.deepEqual(trimmed, { name: "记事本", target: "notepad.exe", arguments: "-a", iconPath: "icon" },
        "all fields are trimmed");
    assert.deepEqual(source, {
        name: "  记事本  ", target: "  notepad.exe  ", arguments: "  -a  ", iconPath: "  icon  "
    }, "sanitizeEntry does not mutate its input");

    assert.equal(W.WheelShortcuts.sanitizeEntry(null), null, "null entry is dropped");
    assert.equal(W.WheelShortcuts.sanitizeEntry(undefined), null, "undefined entry is dropped");
    assert.equal(W.WheelShortcuts.sanitizeEntry({ name: "空目标", target: "   " }), null,
        "empty target dropped");
    assert.equal(W.WheelShortcuts.sanitizeEntry({ name: "空目标" }), null, "missing target dropped");

    const derived = W.WheelShortcuts.sanitizeEntry({
        name: "   ", target: "C:\\Windows\\System32\\notepad.exe"
    });
    assert.ok(derived !== null);
    assert.equal(derived.name, "notepad", "empty name derived from target");
    assert.equal(derived.arguments, "", "missing arguments become empty");
    assert.equal(derived.iconPath, "", "missing icon path becomes empty");

    // DeriveName cases verified against the C# implementation on this machine.
    const deriveCases = [
        ["%SystemRoot%\\System32\\devmgmt.msc", "devmgmt"],
        ["https://example.com/a/b?x=1", "example.com"],
        ["HTTPS://Example.COM:8443/a", "example.com"],
        ["https://user:pw@example.com:99/x", "example.com"],
        ["https:///nohost", "nohost"],
        ["http://localhost:8080/x", "localhost"],
        ["mailto:a@b.com", "b.com"],
        ["ms-settings:", "ms-settings:"],
        ["shell:MyComputerFolder", "shell:MyComputerFolder"],
        ["explorer.exe", "explorer"],
        ["foo.bar.exe", "foo.bar"],
        ["file:///C:/Windows/notepad.exe", "notepad"],
        ["\\\\server\\share\\dir\\app.exe", "app"],
        ["//server/share/file.txt", "file"],
        [".gitignore", "快捷方式"],
        ["C:\\dir\\", "快捷方式"],
        ["C:", "快捷方式"]
    ];
    for (const [target, expected] of deriveCases) {
        assert.equal(W.WheelShortcuts.deriveName(target), expected,
            "deriveName(" + target + ")");
        assert.equal(W.WheelShortcuts.sanitizeEntry({ name: " ", target }).name, expected,
            "sanitizeEntry derives the name from " + target);
    }

    const longName = "n".repeat(W.ConfigLimits.WHEEL_SHORTCUT_NAME_MAX_LENGTH + 5);
    const longTarget = "t".repeat(W.ConfigLimits.WHEEL_SHORTCUT_TARGET_MAX_LENGTH + 100);
    const longArguments = "a".repeat(W.ConfigLimits.WHEEL_SHORTCUT_ARGUMENTS_MAX_LENGTH + 10);
    const longIcon = "i".repeat(W.ConfigLimits.WHEEL_SHORTCUT_ICON_PATH_MAX_LENGTH + 10);
    const clipped = W.WheelShortcuts.sanitizeEntry({
        name: longName, target: longTarget, arguments: longArguments, iconPath: longIcon
    });
    assert.ok(clipped !== null, "over-long entry still sanitizes");
    assert.equal(clipped.name.length, W.ConfigLimits.WHEEL_SHORTCUT_NAME_MAX_LENGTH, "name clipped");
    assert.equal(clipped.target.length, W.ConfigLimits.WHEEL_SHORTCUT_TARGET_MAX_LENGTH, "target clipped");
    assert.equal(clipped.arguments.length, W.ConfigLimits.WHEEL_SHORTCUT_ARGUMENTS_MAX_LENGTH, "arguments clipped");
    assert.equal(clipped.iconPath.length, W.ConfigLimits.WHEEL_SHORTCUT_ICON_PATH_MAX_LENGTH, "icon path clipped");

    // Clip cuts at a UTF-16 boundary and then trims the cut end (C#: trimmed[..max].TrimEnd()).
    const cut = W.WheelShortcuts.sanitizeEntry({
        name: "n".repeat(29) + "   x", target: "cmd.exe"
    });
    assert.equal(cut.name, "n".repeat(29), "trailing whitespace from clipping is trimmed");
});

test("wheel_shortcuts_validate_list_reports_clear_errors", () => {
    assert.deepEqual(W.WheelShortcuts.validateList([]), [], "empty shortcut list is valid");
    assert.deepEqual(W.WheelShortcuts.validateList(null), ["系统快捷方式列表不能为空。"]);
    assert.deepEqual(W.WheelShortcuts.validateList(undefined), ["系统快捷方式列表不能为空。"]);
    assert.deepEqual(W.WheelShortcuts.validateList(W.WheelShortcuts.createDefaults()), [],
        "default shortcut list validates");

    assert.deepEqual(
        W.WheelShortcuts.validateList([{ name: "   ", target: "notepad.exe" }]),
        ["第 1 个系统快捷方式缺少名称。"]
    );
    assert.deepEqual(
        W.WheelShortcuts.validateList([{ name: "记事本", target: "" }]),
        ["第 1 个系统快捷方式缺少启动目标。"]
    );
    assert.deepEqual(
        W.WheelShortcuts.validateList([{}]),
        ["第 1 个系统快捷方式缺少名称。", "第 1 个系统快捷方式缺少启动目标。"],
        "null-like entries report both missing fields"
    );
    assert.deepEqual(
        W.WheelShortcuts.validateList([null]),
        ["第 1 个系统快捷方式缺少名称。", "第 1 个系统快捷方式缺少启动目标。"],
        "a null list entry is validated like an empty WheelShortcut"
    );

    const longName = "n".repeat(31);
    const longTarget = "t".repeat(1025);
    const longArguments = "a".repeat(513);
    const longIcon = "i".repeat(1025);
    assert.deepEqual(
        W.WheelShortcuts.validateList([{
            name: longName, target: longTarget, arguments: longArguments, iconPath: longIcon
        }]),
        [
            "第 1 个系统快捷方式名称不能超过 30 个字符。",
            "第 1 个系统快捷方式启动目标不能超过 1024 个字符。",
            "第 1 个系统快捷方式参数不能超过 512 个字符。",
            "第 1 个系统快捷方式图标路径不能超过 1024 个字符。"
        ]
    );

    const tooManyItems = Array.from({ length: W.ConfigLimits.WHEEL_SHORTCUT_MAX_COUNT + 1 }, (_, i) => ({
        name: "项" + i, target: "cmd.exe", arguments: "", iconPath: ""
    }));
    assert.deepEqual(W.WheelShortcuts.validateList(tooManyItems),
        ["系统快捷方式最多 24 个，当前 25 个。"], "too many shortcut error mentions the limit");
    assert.deepEqual(W.WheelShortcuts.validateList(tooManyItems.slice(0, 24)), [],
        "exactly the maximum count is valid");

    // Field length boundaries: max is accepted, max + 1 is rejected.
    const atLimit = {
        name: "n".repeat(30), target: "t".repeat(1024),
        arguments: "a".repeat(512), iconPath: "i".repeat(1024)
    };
    assert.deepEqual(W.WheelShortcuts.validateList([atLimit]), [], "field maxima are valid");
    assert.deepEqual(W.WheelShortcuts.validateList([{ ...atLimit, name: "n".repeat(31) }]),
        ["第 1 个系统快捷方式名称不能超过 30 个字符。"]);
    assert.deepEqual(W.WheelShortcuts.validateList([{ ...atLimit, target: "t".repeat(1025) }]),
        ["第 1 个系统快捷方式启动目标不能超过 1024 个字符。"]);
    assert.deepEqual(W.WheelShortcuts.validateList([{ ...atLimit, arguments: "a".repeat(513) }]),
        ["第 1 个系统快捷方式参数不能超过 512 个字符。"]);
    assert.deepEqual(W.WheelShortcuts.validateList([{ ...atLimit, iconPath: "i".repeat(1025) }]),
        ["第 1 个系统快捷方式图标路径不能超过 1024 个字符。"]);

    assert.deepEqual(
        W.WheelShortcuts.validateList([
            { name: "好的", target: "cmd.exe" },
            { name: "  ", target: "  " }
        ]).length,
        2,
        "later entries are numbered correctly and both errors reported"
    );
    assert.ok(W.WheelShortcuts.validateList([
        { name: "好的", target: "cmd.exe" },
        { name: "  ", target: "  " }
    ]).every((e) => e.indexOf("第 2 个") >= 0), "second entry errors say 第 2 个");
});

test("wheel_shortcuts_clone_equals_and_null_handling", () => {
    const defaults = W.WheelShortcuts.createDefaults();
    const copy = W.WheelShortcuts.cloneList(defaults);
    assert.deepEqual(copy, defaults);
    assert.notEqual(copy, defaults, "cloneList returns a new list");
    assert.notEqual(copy[0], defaults[0], "cloneList clones entries");
    copy[0].name = "变了";
    assert.equal(defaults[0].name, "此电脑", "cloned entries do not share state");

    assert.deepEqual(W.WheelShortcuts.cloneList(null), [], "cloneList(null) => []");
    assert.deepEqual(W.WheelShortcuts.cloneList(undefined), [], "cloneList(undefined) => []");
    const mixed = W.WheelShortcuts.cloneList([null, defaults[1], undefined, defaults[2]]);
    assert.equal(mixed.length, 2, "cloneList drops null entries");
    assert.deepEqual(mixed, [defaults[1], defaults[2]]);

    assert.ok(W.WheelShortcuts.entryEquals(defaults[0], W.WheelShortcuts.cloneEntry(defaults[0])));
    assert.ok(!W.WheelShortcuts.entryEquals(defaults[0], { ...defaults[0], arguments: "different" }));
    assert.ok(W.WheelShortcuts.entryEquals(null, { name: "", target: "", arguments: "", iconPath: "" }),
        "null entries compare as empty, like ListsEqual");

    assert.ok(W.WheelShortcuts.listsEqual(defaults, W.WheelShortcuts.createDefaults()));
    assert.ok(W.WheelShortcuts.listsEqual(null, null), "null lists are equal");
    assert.ok(!W.WheelShortcuts.listsEqual(null, []), "null list differs from an empty list");
    assert.ok(W.WheelShortcuts.listsEqual([], []));
    assert.ok(!W.WheelShortcuts.listsEqual(defaults, defaults.slice(0, 7)), "length mismatch");
    assert.ok(!W.WheelShortcuts.listsEqual(defaults, W.WheelShortcuts.cloneList(defaults).reverse()),
        "order matters");
    assert.ok(W.WheelShortcuts.listsEqual(
        [null, defaults[0]],
        [{ name: "", target: "", arguments: "", iconPath: "" }, defaults[0]]
    ), "null entries compare as empty");

    assert.deepEqual(W.WheelShortcuts.cloneEntry(defaults[0]), defaults[0]);
});

/* ------------------------------------------------------------------------------------
 * WheelModes / StartupModes
 * ---------------------------------------------------------------------------------- */

test("wheel_modes_default_is_screen_center_and_cursor_follow_is_kept", () => {
    assert.equal(W.WheelModes.DEFAULT, W.WheelModes.SCREEN_CENTER, "default mode constant");
    assert.equal(W.WheelModes.ALL.length, 2, "both modes supported");
    assert.deepEqual(W.WheelModes.ALL, ["ScreenCenter", "CursorFollow"]);
    assert.ok(W.WheelModes.isSupported("ScreenCenter") && W.WheelModes.isSupported("CursorFollow"));
    assert.ok(W.WheelModes.isSupported("cursorfollow"), "mode lookup is case-insensitive");
    assert.ok(!W.WheelModes.isSupported("SomethingElse"));
    assert.ok(!W.WheelModes.isSupported(null) && !W.WheelModes.isSupported("") &&
        !W.WheelModes.isSupported("   "), "null/empty/whitespace modes are unsupported");
    assert.equal(W.WheelModes.normalize("CursorFollow"), W.WheelModes.CURSOR_FOLLOW,
        "legacy mode preserved");
    assert.equal(W.WheelModes.normalize("screencenter"), W.WheelModes.SCREEN_CENTER,
        "screen-center case canonicalized");
    assert.equal(W.WheelModes.normalize("cursorFOLLOW"), W.WheelModes.CURSOR_FOLLOW,
        "cursor-follow case canonicalized");
    assert.equal(W.WheelModes.normalize("SomethingElse"), W.WheelModes.SCREEN_CENTER,
        "unsupported mode falls back to default");
    assert.equal(W.WheelModes.normalize(null), W.WheelModes.SCREEN_CENTER);
    assert.equal(W.WheelModes.normalize(undefined), W.WheelModes.SCREEN_CENTER);
    assert.equal(W.WheelModes.normalize(""), W.WheelModes.SCREEN_CENTER);
    assert.equal(W.WheelModes.normalize("   "), W.WheelModes.SCREEN_CENTER);
    assert.equal(W.WheelModes.normalize(" CursorFollow "), W.WheelModes.SCREEN_CENTER,
        "whitespace-padded modes are not supported");
});

test("startup_modes_defaults_legacy_resolution_and_normalization", () => {
    assert.equal(W.StartupModes.NONE, "None");
    assert.equal(W.StartupModes.NORMAL, "Normal");
    assert.equal(W.StartupModes.ADMIN, "Admin");
    assert.equal(W.StartupModes.DEFAULT, "Normal", "fresh installs default to non-elevated auto-start");

    for (const mode of ["None", "Normal", "Admin", "none", "NORMAL", "aDmIn"]) {
        assert.ok(W.StartupModes.isSupported(mode), mode + " is supported");
    }
    for (const mode of ["", "   ", null, undefined, "Boot", " None ", "Normal ", 1]) {
        assert.ok(!W.StartupModes.isSupported(mode), String(mode) + " is not supported");
    }

    assert.equal(W.StartupModes.normalize("none"), "None");
    assert.equal(W.StartupModes.normalize("ADMIN"), "Admin");
    assert.equal(W.StartupModes.normalize("normal"), "Normal");
    assert.equal(W.StartupModes.normalize("Bogus"), "Normal", "unknown modes fall back to Normal");
    assert.equal(W.StartupModes.normalize(""), "Normal");
    assert.equal(W.StartupModes.normalize(null), "Normal");
    assert.equal(W.StartupModes.normalize(" None "), "Normal", "whitespace-padded values are unknown");

    // Resolve mirrors StartupModes.Resolve(mode, legacyAutoStart).
    assert.equal(W.StartupModes.resolve("Admin", false), "Admin", "explicit mode wins");
    assert.equal(W.StartupModes.resolve("admin", false), "Admin");
    assert.equal(W.StartupModes.resolve("None", true), "None", "explicit None wins over legacy");
    assert.equal(W.StartupModes.resolve("normal", false), "Normal");
    assert.equal(W.StartupModes.resolve("Bogus", true), "Normal", "unknown explicit mode -> Normal");
    assert.equal(W.StartupModes.resolve(null, true), "Admin",
        "legacy AutoStart=true becomes the Admin logon task");
    assert.equal(W.StartupModes.resolve(null, false), "None", "legacy AutoStart=false stays disabled");
    assert.equal(W.StartupModes.resolve(undefined, true), "Admin");
    assert.equal(W.StartupModes.resolve("", false), "None");
    assert.equal(W.StartupModes.resolve("   ", true), "Admin", "whitespace counts as missing");
});

/* ------------------------------------------------------------------------------------
 * Selection helpers from TriggerController / WheelControl
 * ---------------------------------------------------------------------------------- */

test("wheel_selection_helpers_match_trigger_controller_math", () => {
    assert.equal(W.WheelSelection.deadZonePx(64, 1), 64);
    assert.equal(W.WheelSelection.deadZonePx(64, 1.5), 96);
    assert.equal(W.WheelSelection.deadZonePx(64, 2), 128);

    assert.equal(W.WheelSelection.joystickMaxRadiusPx(252, 1), 252);
    assert.equal(W.WheelSelection.joystickMaxRadiusPx(252, 1.5), 378);
    assert.equal(W.WheelSelection.joystickMaxRadiusPx(0.1, 0.5), 1.0,
        "joystick max radius is at least 1px");
    assert.equal(W.WheelSelection.joystickMaxRadiusPx(0, 1), 1.0);

    const joystick = new W.JoystickVector(W.WheelSelection.joystickMaxRadiusPx(252, 1));
    joystick.add(100, 0);
    assert.equal(W.WheelSelection.indexFromVector(joystick, 8, W.WheelSelection.deadZonePx(64, 1)), 2,
        "saturated vector to the right selects sector 2 of 8");
    joystick.reset();
    joystick.add(0, -65);
    assert.equal(W.WheelSelection.indexFromVector(joystick, 8, 64), 0);
    assert.equal(W.WheelSelection.indexFromVector({ x: 0, y: 0 }, 8, 64), -1);

    assert.equal(W.WheelSelection.indexFromPointer(0, -100, 4, 20), 0);
    assert.equal(W.WheelSelection.indexFromPointer(-100, 0, 4, 20), 3);
    assert.equal(W.WheelSelection.indexFromPointer(0, 0, 1, 0), 0);

    assert.equal(W.WheelSelection.angleDegrees(0, 0), 0, "zero vector has angle 0");
    assert.equal(W.WheelSelection.angleDegrees(100, 0), 0);
    assert.equal(W.WheelSelection.angleDegrees(0, 100), 90);
    assert.equal(W.WheelSelection.angleDegrees(-100, 0), 180);
    assert.equal(W.WheelSelection.angleDegrees(0, -100), 270);
    assertClose(W.WheelSelection.angleDegrees(100, 100), 45, 1e-9, "south-east is 45 degrees");
    assertClose(W.WheelSelection.angleDegrees(-100, 100), 135, 1e-9, "south-west is 135 degrees");
    assertClose(W.WheelSelection.angleDegrees(-100, -100), 225, 1e-9, "north-west is 225 degrees");
    assertClose(W.WheelSelection.angleDegrees(100, -100), 315, 1e-9, "north-east is 315 degrees");

    assert.equal(W.WheelSelection.normalizeIndex(-1, 8), -1);
    assert.equal(W.WheelSelection.normalizeIndex(0, 8), 0);
    assert.equal(W.WheelSelection.normalizeIndex(7, 8), 7);
    assert.equal(W.WheelSelection.normalizeIndex(8, 8), -1, "out-of-range index clears selection");
    assert.equal(W.WheelSelection.normalizeIndex(3, 0), -1);
});

/* ------------------------------------------------------------------------------------
 * Page models (not built here)
 *
 * The wheel shell's page contract is owned by TaskbarModel.js / ShortcutStore.js:
 * page ids "taskbar" / "shortcuts", item kinds "taskbar-app" / "shortcut". WheelCore
 * intentionally exports no page builder; it only supplies WheelPageCycle.next for any
 * assembled deck (e.g. taskbar -> shortcuts -> phone -> taskbar).
 * ---------------------------------------------------------------------------------- */

test("wheel_page_cycle_cycles_an_assembled_deck_with_phone_pages", () => {
    // The final deck can mix taskbar, shortcuts and phone pages; cycling is generic.
    const pageIds = ["taskbar", "shortcuts", "phone"];
    let current = 0;
    const visited = [];
    for (let i = 0; i < pageIds.length * 2; i++) {
        visited.push(pageIds[current]);
        current = W.WheelPageCycle.next(current, pageIds.length);
    }
    assert.deepEqual(visited, ["taskbar", "shortcuts", "phone", "taskbar", "shortcuts", "phone"]);
    assert.equal(W.WheelPageCycle.next(pageIds.length - 1, pageIds.length), 0, "wraps to the first page");
});

/* ------------------------------------------------------------------------------------
 * Layout helpers derived from WheelControl.cs
 * ---------------------------------------------------------------------------------- */

test("wheel_layout_geometry_matches_wheel_control", () => {
    assert.equal(W.WheelLayout.OPEN_DURATION_MS, 135);
    assert.equal(W.WheelLayout.PAGE_SWITCH_DURATION_MS, 95);
    assert.equal(W.WheelLayout.PAGE_SWITCH_FROM_PROGRESS, 0.94);

    const eight = W.WheelLayout.compute(252, 64, 8);
    assert.equal(eight.outerRadius, 252);
    assert.equal(eight.innerRadius, 64);
    assert.equal(eight.thickness, 188);
    assertClose(eight.iconRadius, 163.64, 1e-9, "inner + thickness * 0.53");
    assertClose(eight.chordAtIcon, 2 * 163.64 * Math.sin(Math.PI / 8), 1e-9, "chord at icon radius");
    assertClose(eight.tileSize, 75.14678024666794, 1e-9, "tile size for 8 items");
    assertClose(eight.imageInset, eight.tileSize * 0.14, 1e-12, "image inset");
    assertClose(eight.tileRadius, eight.tileSize * 0.295, 1e-12, "tile corner radius");

    const one = W.WheelLayout.compute(252, 64, 1);
    assertClose(one.chordAtIcon, 2 * 163.64, 1e-9, "single item chord is the full diameter");
    assert.equal(one.tileSize, 76, "tile size clamps to 76 DIP maximum");

    const twentyFour = W.WheelLayout.compute(252, 64, 24);
    assertClose(twentyFour.tileSize, 25.631167313867085, 1e-9, "tile size for 24 items");

    const crowded = W.WheelLayout.compute(252, 64, 32);
    assert.equal(crowded.tileSize, 20, "tile size clamps to 20 DIP minimum");
    assert.equal(W.WheelLayout.compute(252, 64, 0).tileSize, 20, "no items keeps the minimum tile");

    // Inner radius clamp: Math.Clamp(deadZone, 16, Math.Max(20, outer - 70)).
    assert.equal(W.WheelLayout.compute(252, 500, 8).innerRadius, 182, "dead zone clamps to outer - 70");
    assert.equal(W.WheelLayout.compute(252, 0, 8).innerRadius, 16, "dead zone clamps to 16 minimum");
    assert.equal(W.WheelLayout.compute(252, 20, 8).innerRadius, 20, "non-degenerate dead zone passes through");
    assert.equal(W.WheelLayout.compute(80, 0, 8).innerRadius, 16);
    assert.equal(W.WheelLayout.compute(80, 100, 8).innerRadius, 20, "inner max is max(20, outer - 70)");
    assert.equal(W.WheelLayout.compute(40, 64, 8).outerRadius, 80,
        "outer radius mirrors the WheelControl Radius minimum");

    // Selection blend / progress: one-shot selection curve timings.
    assertClose(W.WheelLayout.selectionBlend(0), 0.62, 1e-12, "selection blend starts at 0.62");
    assertClose(W.WheelLayout.selectionBlend(1), 1.0, 1e-12, "selection blend settles at 1");
    assertClose(W.WheelLayout.selectionBlend(0.5), 0.9525, 1e-12, "selection blend midpoint");
    assertClose(W.WheelLayout.selectionBlend(NaN), 0.62, 1e-12, "invalid progress uses eased zero");
    assertClose(W.WheelLayout.selectionProgress(0), 0, 1e-12);
    assertClose(W.WheelLayout.selectionProgress(0.17), 0.5, 1e-12, "selection duration is 0.34s");
    assertClose(W.WheelLayout.selectionProgress(0.34), 1, 1e-12);
    assertClose(W.WheelLayout.selectionProgress(1), 1, 1e-12, "progress clamps at one");
    assertClose(W.WheelLayout.selectionProgress(-1), 0, 1e-12);
    assertClose(W.WheelLayout.selectionProgress(NaN), 0, 1e-12);
});
