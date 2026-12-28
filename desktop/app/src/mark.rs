// SPDX-License-Identifier: GPL-3.0-or-later
//! The KiteThread / 鸢线互联 mark (`assets/brand/icon.svg`): a warm-orange
//! kite trailing a teal thread, on a deep-indigo tile with a soft glow.
//! Drawn in code at any pixel size: the tray, window and toast icons at
//! runtime, and the executable's icon at build time (`build.rs` includes this
//! file), so every size is sharp without bitmap assets.
//!
//! The one-colour glyph (tray, menu bar, symbolic icon, the app's own mark)
//! draws the kite and its thread alone, without the tile, a little larger so
//! it fills the square like other tray icons.

/// Deep-indigo tile, its glow, the teal rim, and the kite, its struts and the
/// thread (indigo / teal / warm-orange palette, `assets/brand/README.md`).
const TILE: [f32; 3] = rgb(0x14, 0x1B, 0x3A);
const GLOW: [f32; 3] = rgb(0x25, 0x33, 0x6E);
const RIM: [f32; 3] = rgb(0x2F, 0xC6, 0xB4);
const KITE: [f32; 3] = rgb(0xF2, 0xA0, 0x3D);
const KITE_HI: [f32; 3] = rgb(0xFF, 0xD0, 0x8A);
const THREAD: [f32; 3] = rgb(0x2F, 0xC6, 0xB4);

/// The kite in the 100×100 design grid, y down: top, right, bottom, left.
const KITE_POLY: [(f32, f32); 4] = [(50.0, 12.0), (74.0, 40.0), (50.0, 84.0), (26.0, 40.0)];
/// The kite's two cross struts: top→bottom and left→right.
const STRUT_A: ((f32, f32), (f32, f32)) = ((50.0, 12.0), (50.0, 84.0));
const STRUT_B: ((f32, f32), (f32, f32)) = ((26.0, 40.0), (74.0, 40.0));
/// The thread, from the kite's tail out to the lower right, as a smooth
/// polyline.
const THREAD_POINTS: [(f32, f32); 11] = [
    (50.0, 84.0),
    (50.6, 86.4),
    (52.0, 88.7),
    (54.4, 90.7),
    (57.7, 92.3),
    (61.7, 93.4),
    (66.3, 94.2),
    (71.3, 94.7),
    (76.4, 94.9),
    (80.0, 95.0),
    (82.0, 95.0),
];

/// The one-colour glyph is drawn a little larger than the tile's mark.
const GLYPH_SCALE: f32 = 1.05;
/// Kept for callers that keyed small-size drawings off it (no longer used).
#[allow(dead_code)]
pub const KNOCKOUT_FROM: usize = 32;

/// Supersampling grid per pixel (SS×SS samples) for smooth edges.
const SS: usize = 4;

const fn rgb(r: u8, g: u8, b: u8) -> [f32; 3] {
    [r as f32, g as f32, b as f32]
}

/// Sizes in the design grid: the small sizes are drawn bolder.
struct Geometry {
    inset: f32,
    corner: f32,
    strut_half: f32,
    thread_half: f32,
}

impl Geometry {
    fn for_size(size: usize) -> Self {
        if size <= 32 {
            Geometry { inset: 2.0, corner: 20.0, strut_half: 1.7, thread_half: 2.3 }
        } else {
            Geometry { inset: 4.0, corner: 22.0, strut_half: 1.25, thread_half: 1.65 }
        }
    }
}

/// Renders the mark as straight-alpha RGBA, row by row, `size`×`size`.
pub fn render(size: usize) -> Vec<u8> {
    let g = Geometry::for_size(size);
    let unit = 100.0 / size as f32;
    // The rim is at least about a pixel wide, so the tile keeps an edge on dark taskbars.
    let rim = (1.5f32).max(unit * 0.6);

    let mut out = vec![0u8; size * size * 4];
    for py in 0..size {
        for px in 0..size {
            let mut color = [0f32; 3];
            let mut covered = 0usize;
            for sy in 0..SS {
                for sx in 0..SS {
                    // The sample in the design grid.
                    let x = (px as f32 + (sx as f32 + 0.5) / SS as f32) * unit;
                    let y = (py as f32 + (sy as f32 + 0.5) / SS as f32) * unit;
                    let edge = rounded_square_distance(x, y, g.inset, g.corner);
                    if edge > 0.0 {
                        continue;
                    }
                    covered += 1;
                    let paint = if point_in_polygon((x, y), &KITE_POLY) {
                        if dist_to_segment((x, y), STRUT_A.0, STRUT_A.1) <= g.strut_half
                            || dist_to_segment((x, y), STRUT_B.0, STRUT_B.1) <= g.strut_half
                        {
                            KITE_HI
                        } else {
                            KITE
                        }
                    } else if dist_to_polyline((x, y), &THREAD_POINTS, g.thread_half) {
                        THREAD
                    } else if -edge <= rim {
                        mix(TILE, RIM, 0.35)
                    } else {
                        // The glow fades from the middle to the tile colour at 40 units.
                        let d = ((x - 50.0) * (x - 50.0) + (y - 50.0) * (y - 50.0)).sqrt();
                        let t = (d / 40.0).min(1.0);
                        mix(GLOW, TILE, t)
                    };
                    for c in 0..3 {
                        color[c] += paint[c];
                    }
                }
            }
            if covered == 0 {
                continue;
            }
            let i = (py * size + px) * 4;
            for c in 0..3 {
                out[i + c] = (color[c] / covered as f32).round() as u8;
            }
            out[i + 3] = ((covered as f32 / (SS * SS) as f32) * 255.0).round() as u8;
        }
    }
    out
}

/// The mark in one colour, for the tray (#479): the kite and its thread only,
/// no tile, a little larger so it fills the square like other tray icons.
/// Straight-alpha RGBA, `size`×`size`.
// Only the Windows tray and the macOS menu bar draw it; the build script and
// the other systems compile this file too.
#[allow(dead_code)]
pub fn render_glyph(size: usize, color: [u8; 3]) -> Vec<u8> {
    let unit = 100.0 / size as f32;
    let thread_half = if size <= 32 { 2.3 } else { 1.9 };
    let mut out = vec![0u8; size * size * 4];
    for py in 0..size {
        for px in 0..size {
            let mut inside = 0usize;
            for sy in 0..SS {
                for sx in 0..SS {
                    let x = (px as f32 + (sx as f32 + 0.5) / SS as f32) * unit;
                    let y = (py as f32 + (sy as f32 + 0.5) / SS as f32) * unit;
                    // Back into the design grid, then the glyph's scale.
                    let xd = 50.0 + (x - 50.0) / GLYPH_SCALE;
                    let yd = 50.0 + (y - 50.0) / GLYPH_SCALE;
                    if point_in_polygon((xd, yd), &KITE_POLY)
                        || dist_to_polyline((xd, yd), &THREAD_POINTS, thread_half)
                    {
                        inside += 1;
                    }
                }
            }
            if inside == 0 {
                continue;
            }
            let i = (py * size + px) * 4;
            out[i..i + 3].copy_from_slice(&color);
            out[i + 3] = ((inside as f32 / (SS * SS) as f32) * 255.0).round() as u8;
        }
    }
    out
}

/// The one-colour glyph as closed outlines in the 100×100 grid (y down),
/// scaled as [`render_glyph`] draws it, for vector uses: the Linux symbolic
/// icon and the app's own mark (`cargo xtask icons` writes both). Every
/// outline winds the same way, so a nonzero fill unites them.
#[allow(dead_code)]
pub fn glyph_outlines(large: bool) -> Vec<Vec<(f32, f32)>> {
    let scale = |p: (f32, f32)| (50.0 + (p.0 - 50.0) * GLYPH_SCALE, 50.0 + (p.1 - 50.0) * GLYPH_SCALE);
    let thread_half = if large { 1.9 } else { 2.3 };
    let mut outlines = Vec::new();
    outlines.push(KITE_POLY.iter().map(|&p| scale(p)).collect::<Vec<_>>());
    let thread: Vec<(f32, f32)> = THREAD_POINTS.iter().map(|&p| scale(p)).collect();
    outlines.push(stroke_outline(&thread, thread_half));
    for outline in &mut outlines {
        if signed_area(outline) < 0.0 {
            outline.reverse();
        }
    }
    outlines
}

/// The outlines as SVG path data, scaled from the 100-unit grid to `grid`
/// units, with two decimals.
#[allow(dead_code)]
pub fn svg_path(outlines: &[Vec<(f32, f32)>], grid: f32) -> String {
    let scale = grid / 100.0;
    let mut d = String::new();
    for outline in outlines {
        for (i, p) in outline.iter().enumerate() {
            let command = if i == 0 { "M" } else { "L" };
            let x = number(p.0 * scale);
            let y = number(p.1 * scale);
            d.push_str(&format!("{command}{x} {y}"));
        }
        d.push('Z');
    }
    d
}

/// A coordinate with at most two decimals and no trailing zeros.
fn number(v: f32) -> String {
    let text = format!("{v:.2}");
    let text = text.trim_end_matches('0').trim_end_matches('.');
    if text == "-0" { "0".to_owned() } else { text.to_owned() }
}

/// The Linux symbolic icon (`desktop/packaging/linux/nectarlink-symbolic.svg`):
/// the kite and thread as a fill that panels recolor (GNOME by its #bebebe,
/// KDE Plasma by `ColorScheme-Text`).
#[allow(dead_code)]
pub fn symbolic_svg() -> String {
    format!(
        "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"16\" height=\"16\" viewBox=\"0 0 100 100\">\n\
         \x20 <style type=\"text/css\" id=\"current-color-scheme\">.ColorScheme-Text {{ color: #bebebe; }}</style>\n\
         \x20 <path class=\"ColorScheme-Text\" fill=\"currentColor\" d=\"{}\"/>\n\
         </svg>\n",
        svg_path(&glyph_outlines(false), 100.0)
    )
}

/// A stroke of half-width `half` along an open polyline, with round caps,
/// as one closed outline: out along one side, around the end, back along
/// the other side, around the start.
fn stroke_outline(points: &[(f32, f32)], half: f32) -> Vec<(f32, f32)> {
    const CAP_STEPS: usize = 12;
    let n = points.len();
    let normal = |a: (f32, f32), b: (f32, f32)| {
        let (dx, dy) = (b.0 - a.0, b.1 - a.1);
        let len = (dx * dx + dy * dy).sqrt();
        (-dy / len, dx / len)
    };
    let normals: Vec<(f32, f32)> = (0..n)
        .map(|i| {
            let a = normal(points[i.saturating_sub(1)], points[(i + 1).min(n - 1)]);
            if i == 0 || i == n - 1 {
                return a;
            }
            let (b, c) = (normal(points[i - 1], points[i]), normal(points[i], points[i + 1]));
            let (x, y) = (b.0 + c.0, b.1 + c.1);
            let len = (x * x + y * y).sqrt();
            (x / len, y / len)
        })
        .collect();
    let mut outline = Vec::with_capacity(n * 2 + CAP_STEPS * 2);
    outline.extend(points.iter().zip(&normals).map(|(p, m)| (p.0 + m.0 * half, p.1 + m.1 * half)));
    let cap = |outline: &mut Vec<(f32, f32)>, centre: (f32, f32), from: (f32, f32)| {
        let start = from.1.atan2(from.0);
        for step in 1..CAP_STEPS {
            let angle = start - std::f32::consts::PI * step as f32 / CAP_STEPS as f32;
            outline.push((centre.0 + angle.cos() * half, centre.1 + angle.sin() * half));
        }
    };
    cap(&mut outline, points[n - 1], normals[n - 1]);
    outline.extend(points.iter().zip(&normals).rev().map(|(p, m)| (p.0 - m.0 * half, p.1 - m.1 * half)));
    cap(&mut outline, points[0], (-normals[0].0, -normals[0].1));
    outline
}

/// Twice the signed area (positive: clockwise on a y-down screen).
fn signed_area(points: &[(f32, f32)]) -> f32 {
    let n = points.len();
    (0..n)
        .map(|i| {
            let (a, b) = (points[i], points[(i + 1) % n]);
            a.0 * b.1 - b.0 * a.1
        })
        .sum()
}

/// The mark as a PNG at `size` (zlib-compressed RGBA): the `.exe` icon's
/// 256 px frame and the Linux packages' hicolor icons.
#[allow(dead_code)]
pub fn render_png(size: usize) -> Vec<u8> {
    encode_png(&render(size), size)
}

/// Straight-alpha RGBA rows as a PNG.
#[allow(dead_code)]
pub fn encode_png(rgba: &[u8], size: usize) -> Vec<u8> {
    let side = u32::try_from(size).expect("an icon size");
    let mut raw = Vec::with_capacity((size * 4 + 1) * size);
    for row in rgba.chunks_exact(size * 4) {
        // Filter type 0: the row as is.
        raw.push(0);
        raw.extend_from_slice(row);
    }
    let mut ihdr = Vec::with_capacity(13);
    ihdr.extend_from_slice(&side.to_be_bytes());
    ihdr.extend_from_slice(&side.to_be_bytes());
    // 8 bits per channel, RGBA, deflate, no filter variants, not interlaced.
    ihdr.extend_from_slice(&[8, 6, 0, 0, 0]);
    let mut png = b"\x89PNG\r\n\x1a\n".to_vec();
    for (kind, data) in [
        (b"IHDR", ihdr),
        (b"IDAT", miniz_oxide::deflate::compress_to_vec_zlib(&raw, 9)),
        (b"IEND", Vec::new()),
    ] {
        png.extend_from_slice(&u32::try_from(data.len()).expect("small").to_be_bytes());
        let start = png.len();
        png.extend_from_slice(kind);
        png.extend_from_slice(&data);
        let crc = crc32(&png[start..]);
        png.extend_from_slice(&crc.to_be_bytes());
    }
    png
}

/// CRC-32 (ISO 3309), as PNG chunks use.
fn crc32(bytes: &[u8]) -> u32 {
    let mut crc = 0xFFFF_FFFFu32;
    for &byte in bytes {
        crc ^= u32::from(byte);
        for _ in 0..8 {
            crc = if crc & 1 != 0 { (crc >> 1) ^ 0xEDB8_8320 } else { crc >> 1 };
        }
    }
    !crc
}

fn mix(a: [f32; 3], b: [f32; 3], t: f32) -> [f32; 3] {
    [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t]
}

/// Whether `p` is inside the simple polygon `poly` (ray casting, even-odd).
fn point_in_polygon(p: (f32, f32), poly: &[(f32, f32)]) -> bool {
    let mut inside = false;
    let n = poly.len();
    let mut j = n - 1;
    for i in 0..n {
        let (xi, yi) = poly[i];
        let (xj, yj) = poly[j];
        if (yi > p.1) != (yj > p.1) && p.0 < (xj - xi) * (p.1 - yi) / (yj - yi) + xi {
            inside = !inside;
        }
        j = i;
    }
    inside
}

/// Whether `p` is within `half` of the polyline `points`.
fn dist_to_polyline(p: (f32, f32), points: &[(f32, f32)], half: f32) -> bool {
    points.windows(2).any(|w| dist_to_segment(p, w[0], w[1]) <= half)
}

/// How far (x, y) is outside the rounded square from `inset` to
/// `100 - inset` with corner radius `r` (negative inside).
fn rounded_square_distance(x: f32, y: f32, inset: f32, r: f32) -> f32 {
    let (lo, hi) = (inset + r, 100.0 - inset - r);
    let qx = (x.clamp(lo, hi) - x).abs();
    let qy = (y.clamp(lo, hi) - y).abs();
    if x > lo && x < hi || y > lo && y < hi {
        let to_x = (x - inset).min(100.0 - inset - x);
        let to_y = (y - inset).min(100.0 - inset - y);
        return -to_x.min(to_y);
    }
    (qx * qx + qy * qy).sqrt() - r
}

fn dist_to_segment(p: (f32, f32), a: (f32, f32), b: (f32, f32)) -> f32 {
    let (dx, dy) = (b.0 - a.0, b.1 - a.1);
    let len2 = dx * dx + dy * dy;
    let t = if len2 == 0.0 { 0.0 } else { (((p.0 - a.0) * dx + (p.1 - a.1) * dy) / len2).clamp(0.0, 1.0) };
    let (qx, qy) = (a.0 + t * dx, a.1 + t * dy);
    ((p.0 - qx).powi(2) + (p.1 - qy).powi(2)).sqrt()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pixel(img: &[u8], size: usize, x: usize, y: usize) -> [u8; 4] {
        let i = (y * size + x) * 4;
        [img[i], img[i + 1], img[i + 2], img[i + 3]]
    }

    fn close(a: [u8; 3], b: [u8; 3], tol: i32) -> bool {
        (0..3).all(|i| (a[i] as i32 - b[i] as i32).abs() <= tol)
    }

    #[test]
    fn corners_are_transparent_and_the_kite_is_in_the_middle() {
        let size = 100;
        let img = render(size);
        assert_eq!(img.len(), size * size * 4);
        assert_eq!(pixel(&img, size, 0, 0)[3], 0, "rounded corner");
        // A point well inside the kite's body, away from both struts.
        let body = pixel(&img, size, 40, 55);
        assert_eq!(body[3], 255);
        assert!(close([body[0], body[1], body[2]], [0xF2, 0xA0, 0x3D], 3), "kite body {body:?}");
        // Above the kite, on the tile: dark.
        let tile = pixel(&img, size, 50, 7);
        assert!(tile[0] < 0x60 && tile[3] == 255, "{tile:?}");
    }

    #[test]
    fn the_thread_is_drawn_in_teal() {
        let size = 100;
        let img = render(size);
        let thread = pixel(&img, size, 80, 95);
        assert_eq!(thread[3], 255);
        assert!(close([thread[0], thread[1], thread[2]], [0x2F, 0xC6, 0xB4], 12), "thread {thread:?}");
    }

    #[test]
    fn the_glyph_is_one_colour_on_nothing() {
        for size in [16, 20, 24, 32, 48] {
            let img = render_glyph(size, [255, 255, 255]);
            assert_eq!(pixel(&img, size, 0, 0)[3], 0, "corner at {size}");
            assert!(img.chunks(4).all(|p| p[3] == 0 || p[..3] == [255, 255, 255]));
            // The kite fills the middle third.
            assert!(img.chunks(4).any(|p| p[3] == 255), "drawn at {size}");
            let c = size / 2;
            assert_eq!(pixel(&img, size, c, c)[3], 255, "kite at {size}");
        }
    }

    #[test]
    fn the_outlines_cover_what_the_raster_glyph_fills() {
        for (large, size) in [(false, 24), (true, 64)] {
            let outlines = glyph_outlines(large);
            assert_eq!(outlines.len(), 2, "the kite and the thread");
            assert!(outlines.iter().all(|o| signed_area(o) > 0.0), "one winding");
            let img = render_glyph(size, [255, 255, 255]);
            let unit = 100.0 / size as f32;
            for y in 0..size {
                for x in 0..size {
                    let p = ((x as f32 + 0.5) * unit, (y as f32 + 0.5) * unit);
                    let filled = outlines.iter().any(|o| point_in_polygon(p, o));
                    let alpha = pixel(&img, size, x, y)[3];
                    if alpha == 255 {
                        assert!(filled, "({x}, {y}) at {size}: raster ink, no outline");
                    } else if alpha == 0 {
                        assert!(!filled, "({x}, {y}) at {size}: outline, no raster ink");
                    }
                }
            }
        }
    }

    #[test]
    fn the_symbolic_icon_is_a_recolourable_fill() {
        let svg = symbolic_svg();
        assert!(svg.contains("ColorScheme-Text") && svg.contains("#bebebe") && svg.contains("currentColor"));
        assert!(!svg.contains("stroke"));
        assert_eq!(svg.matches('Z').count(), 2);
    }

    #[test]
    fn the_png_holds_the_rendered_pixels() {
        let size = 48;
        let png = render_png(size);
        assert_eq!(&png[..8], b"\x89PNG\r\n\x1a\n");
        assert_eq!(&png[12..16], b"IHDR");
        assert_eq!(u32::from_be_bytes(png[16..20].try_into().unwrap()), 48);
        let mut at = 8;
        let mut data = Vec::new();
        while at < png.len() {
            let len = u32::from_be_bytes(png[at..at + 4].try_into().unwrap()) as usize;
            let body = &png[at + 4..at + 8 + len];
            let crc = u32::from_be_bytes(png[at + 8 + len..at + 12 + len].try_into().unwrap());
            assert_eq!(crc32(body), crc);
            if &body[..4] == b"IDAT" {
                data.extend_from_slice(&body[4..]);
            }
            at += 12 + len;
        }
        let raw = miniz_oxide::inflate::decompress_to_vec_zlib(&data).unwrap();
        let rgba = render(size);
        assert_eq!(raw.len(), (size * 4 + 1) * size);
        for (row, pixels) in raw.chunks(size * 4 + 1).zip(rgba.chunks(size * 4)) {
            assert_eq!(row[0], 0);
            assert_eq!(&row[1..], pixels);
        }
    }

    #[test]
    fn renders_every_tray_size() {
        for size in [16, 20, 24, 32, 48, 64, 256] {
            let img = render(size);
            assert!(img.chunks(4).any(|p| p[3] == 255), "{size}px has an opaque tile");
        }
    }
}
