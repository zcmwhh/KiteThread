# The KiteThread / 鸢线互联 mark

A kite and its thread: a warm-orange kite drawn as a simple diamond with two
lighter cross struts, trailing a thin teal line. It reads as "a kite on a
thread" — two things kept connected — and is deliberately **not** the
NectarLink mark (no bee, no two loops, no honey palette). It is a new,
original mark for this unofficial fork.

| File | What it is |
|---|---|
| `icon.svg` | The full-colour app icon: deep-indigo tile, soft glow, teal rim |
| `icon-flat.svg` | The same without the tile and glow, for flat contexts |
| `icon-mono.svg` | The mark alone in white, for one-colour uses (notifications, themed icons) |
| `icon-512.png` | `icon.svg` at 512 × 512 |

The apps draw the mark themselves from the same geometry:
`desktop/app/src/mark.rs` (the Windows `.ico`, window/taskbar icon, tray and
notifications at every size) and
`android/app/src/main/res/drawable/ic_launcher_*.xml` and `ic_notification.xml`.

Palette (indigo / teal / warm orange):

| Token | Hex | Used for |
|---|---|---|
| Tile | `#141B3A` | app-icon background |
| Glow | `#25336E` | centre of the tile's radial glow |
| Teal | `#2FC6B4` | the thread, and the tile rim |
| Kite | `#F2A03D` | the kite's body |
| Kite highlight | `#FFD08A` | the kite's cross struts |

KiteThread is an unofficial fork based on NectarLink. The KiteThread /
鸢线互联 name and this mark belong to this fork; the NectarLink name and logo
remain under the upstream [trademark policy](../../TRADEMARKS.md).
