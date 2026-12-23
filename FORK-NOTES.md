# Hand-Brain fork — working notes

This repository is a **GPL-3.0-or-later fork of NectarLink v0.1.7**
(upstream: <https://github.com/thtbee/nectarlink>). The tag `v0.1.7`
(`b2ec322`) is the pinned upstream baseline. The work branch is
`feature/wheel-light-tray`.

The fork adds the following desktop features on top of NectarLink:

1. A taskbar-attached phone status widget (phone name, battery, charging and
   connection state on hover). It is not a tray icon; NectarLink keeps a
   single application tray icon.
2. An automatic lightweight tray mode. Clicking the main window's close
   button immediately hides the main window and releases its QML caches.
   Phone connections, notifications, global shortcuts and **already-open
   phone app windows** are left untouched. Explicit exit remains in the
   tray menu.
3. The QuickWheel interaction and pages are ported into the NectarLink
   desktop application (one process, shared theme and shortcut settings):
   hold CapsLock for about 280 ms, drag to select, release to trigger; short
   CapsLock taps still switch CapsLock; left-click cycles pages; right-click
   or Esc cancels. Pages include phone functions (notifications, messages,
   calls, apps), taskbar applications, and user-defined system shortcuts.
   Phone functions open in rootless popups rather than bringing up the main
   window.

## Upstream licence and notices

NectarLink's licence arrangement is unchanged:

- desktop, Android and CLI applications: GPL-3.0-or-later (see `LICENSE`
  and `LICENSES/GPL-3.0-or-later.txt`);
- core libraries: MPL-2.0;
- docs/protocol: CC BY 4.0;
- NectarLink name and logo: see `TRADEMARKS.md` (not used for the fork's
  public branding).

The QuickWheel v1.6.0 sources are MIT-licensed:
<https://github.com/zcmwhh/QuickWheel>. Code and behaviour ported from that
project remain under the MIT notice reproduced in
`LICENSES/MIT-QuickWheel.txt`; the combined application is distributed under
GPL-3.0-or-later. See `THIRD-PARTY-NOTICES` generation in
`desktop/app/docs` / packaging scripts for bundled dependencies.

## Current verification environment

The development machine has no Qt 6.12, MSVC Build Tools or complete desktop
build toolchain installed. Build/test results recorded in this fork must
distinguish:

- pure-logic tests that ran (Node / JavaScript; see `desktop/app/tests`);
- source-level integration and static checks;
- full desktop builds and on-device checks that still need a Qt 6.12 + MSVC
  environment and a paired Android phone.

See [`docs/technical/fork-quickwheel-light-mode.md`](docs/technical/fork-quickwheel-light-mode.md)
for the integration details, tests that ran in this round, and the known
limits of the first version.
