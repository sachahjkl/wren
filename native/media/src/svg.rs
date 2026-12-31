//! SVG documents as images, with resvg (usvg parses and simplifies, tiny-skia rasterises).
//!
//! The rules of an SVG shown as an image ("secure static mode" of SVG Integration): no script (resvg has none), no
//! external resource of any kind (images, fonts, style sheets: only data: URLs for <image>), no animation (the first
//! frame), no interaction. Fonts come from the system.
//!
//! Hostile documents are bounded before usvg builds anything: the encoded size (the caller), entity expansion of the
//! DTD (the "billion laughs" and its quadratic variant), the number of XML nodes, the nesting depth, and the number of
//! nodes `<use>` references and markers would instantiate (an exponential `<use>` chain); usvg's own tree is counted
//! again afterwards. Rendering is bounded by an estimate of the pixels it touches (every node's box, layers, filters),
//! scaled to the requested size, checked before drawing. Recursion depth (usvg and resvg recurse per nesting level and
//! per `<use>`) is bounded by the same depth limit, so the decoding thread's stack is enough.

use crate::{
    check_size, scale, Info, Limits, ERR_CANCELLED, ERR_CORRUPT, ERR_TOO_COMPLEX, ERR_TOO_MUCH_MEMORY,
    ERR_UNSUPPORTED,
};
use resvg::tiny_skia::{PixmapMut, Transform};
use resvg::usvg::{self, fontdb, roxmltree, ImageHrefResolver, ImageKind, Node, Options, Tree};
use std::collections::{HashMap, HashSet};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, OnceLock};

#[cfg(any(test, target_os = "windows"))]
#[path = "svg_fonts_windows.rs"]
mod windows_fonts;

const SVG_NS: &str = "http://www.w3.org/2000/svg";
const XLINK_NS: &str = "http://www.w3.org/1999/xlink";

#[derive(Clone, Copy, Debug, PartialEq)]
struct Par {
    align: Option<(f32, f32)>,   // None = "none" (stretch)
    slice: bool,
}

pub struct Doc {
    tree: Tree,
    view_box: Option<[f32; 4]>,
    par: Par,
    size: (f32, f32),
    cost: f64,   // pixels touched when drawn at `size` (1 user unit = 1 pixel)
}

// The tree is shared by the decoding threads (rendered at several sizes at once).
const _: fn() = || {
    fn sync<T: Send + Sync>() {}
    sync::<Doc>();
};

static NO_FONTS: OnceLock<Arc<fontdb::Database>> = OnceLock::new();

/// The system's fonts, loaded once (on the first document with text), shared by every document.
fn system_fonts(cancelled: &dyn Fn(bool) -> bool) -> Result<Arc<fontdb::Database>, i32> {
    let configure = |mut db: fontdb::Database| {
        db.set_serif_family(generic_family("serif", "Times New Roman"));
        db.set_sans_serif_family(generic_family("sans-serif", "Arial"));
        db.set_monospace_family(generic_family("monospace", "Consolas"));
        db.set_cursive_family(generic_family("cursive", "Comic Sans MS"));
        db.set_fantasy_family(generic_family("fantasy", "Impact"));
        db
    };
    #[cfg(target_os = "windows")]
    {
        static FONTS: windows_fonts::FontCache = windows_fonts::FontCache::new();
        FONTS.get(cancelled, || {
            let mut db = fontdb::Database::new();
            windows_fonts::load_system_fonts(&mut db, || cancelled(true))?;
            Ok(configure(db))
        })
    }
    #[cfg(not(target_os = "windows"))]
    {
        static FONTS: OnceLock<Arc<fontdb::Database>> = OnceLock::new();
        if cancelled(false) {
            return Err(ERR_CANCELLED);
        }
        Ok(FONTS
            .get_or_init(|| {
                let mut db = fontdb::Database::new();
                db.load_system_fonts();
                Arc::new(configure(db))
            })
            .clone())
    }
}

/// The family of a generic name: on Linux the one the system's configuration picks (fc-match monospace), as the page's
/// own text gets (src/style/settings.odin, FONT_*); elsewhere the font Windows has.
fn generic_family(generic: &str, windows: &str) -> String {
    #[cfg(target_os = "linux")]
    if let Some(family) = fontconfig::configured_family(generic) {
        return family;
    }
    let _ = generic;
    windows.to_string()
}

/// fontconfig, which the program links already (the toolkit's system fonts): the family its configuration matches a name to.
#[cfg(target_os = "linux")]
mod fontconfig {
    use std::ffi::{c_char, c_int, c_void, CStr, CString};

    const FC_MATCH_PATTERN: c_int = 0;
    const FC_RESULT_MATCH: c_int = 0;

    #[link(name = "fontconfig")]
    extern "C" {
        fn FcInit() -> c_int;
        fn FcPatternCreate() -> *mut c_void;
        fn FcPatternDestroy(p: *mut c_void);
        fn FcPatternAddString(p: *mut c_void, object: *const c_char, s: *const c_char) -> c_int;
        fn FcConfigSubstitute(config: *mut c_void, p: *mut c_void, kind: c_int) -> c_int;
        fn FcDefaultSubstitute(p: *mut c_void);
        fn FcFontMatch(config: *mut c_void, p: *mut c_void, result: *mut c_int) -> *mut c_void;
        fn FcPatternGetString(p: *mut c_void, object: *const c_char, n: c_int, s: *mut *const c_char) -> c_int;
    }

    pub fn configured_family(name: &str) -> Option<String> {
        let name = CString::new(name).ok()?;
        // SAFETY: fontconfig's documented C API; every pattern made here is destroyed here, and the family string read
        // from the match is copied before the match is destroyed.
        unsafe {
            if FcInit() == 0 {
                return None;
            }
            let p = FcPatternCreate();
            if p.is_null() {
                return None;
            }
            FcPatternAddString(p, c"family".as_ptr(), name.as_ptr());
            FcConfigSubstitute(std::ptr::null_mut(), p, FC_MATCH_PATTERN);
            FcDefaultSubstitute(p);
            let mut result: c_int = 0;
            let m = FcFontMatch(std::ptr::null_mut(), p, &mut result);
            FcPatternDestroy(p);
            if m.is_null() {
                return None;
            }
            let mut family: *const c_char = std::ptr::null();
            let found = FcPatternGetString(m, c"family".as_ptr(), 0, &mut family) == FC_RESULT_MATCH && !family.is_null();
            let out = found.then(|| CStr::from_ptr(family).to_string_lossy().into_owned());
            FcPatternDestroy(m);
            out
        }
    }
}

////////////////////////////////
// Limits before parsing

/// Bytes the document's internal entities expand to; refused past `max`.
fn check_entities(text: &str, max: u64) -> Result<(), i32> {
    let Some(dt) = text.find("<!DOCTYPE") else { return Ok(()) };
    let rest = &text[dt..];
    let Some(open) = rest.find('[') else { return Ok(()) };
    let gt = rest.find('>').unwrap_or(rest.len());
    if gt < open {
        return Ok(());   // no internal subset
    }
    let subset_start = dt + open + 1;
    let Some(close) = text[subset_start..].find("]") else { return Err(ERR_CORRUPT) };
    let subset = &text[subset_start..subset_start + close];
    let body = &text[subset_start + close..];
    let mut decls: HashMap<&str, &str> = HashMap::new();
    let mut s = subset;
    while let Some(i) = s.find("<!ENTITY") {
        s = s[i + 8..].trim_start();
        if let Some(r) = s.strip_prefix('%') {
            s = r.trim_start();
        }
        let name_end = s.find(|c: char| c.is_whitespace()).unwrap_or(s.len());
        let name = &s[..name_end];
        s = s[name_end..].trim_start();
        let value = match s.chars().next() {
            Some(q @ ('"' | '\'')) => {
                let end = s[1..].find(q).ok_or(ERR_CORRUPT)?;
                let v = &s[1..1 + end];
                s = &s[1 + end + 1..];
                v
            }
            _ => "",   // external: not loaded
        };
        decls.entry(name).or_insert(value);
    }
    if decls.is_empty() {
        return Ok(());
    }
    fn expanded<'a>(name: &'a str, decls: &HashMap<&'a str, &'a str>, memo: &mut HashMap<&'a str, u64>, depth: u32) -> u64 {
        if let Some(&n) = memo.get(name) {
            return n;
        }
        if depth > 16 {
            return u64::MAX / 4;
        }
        let Some(v) = decls.get(name) else { return name.len() as u64 + 2 };
        let n = refs(v, decls, memo, depth + 1);
        memo.insert(name, n);
        n
    }
    fn refs<'a>(v: &'a str, decls: &HashMap<&'a str, &'a str>, memo: &mut HashMap<&'a str, u64>, depth: u32) -> u64 {
        let mut total = 0u64;
        let mut t = v;
        while let Some(i) = t.find('&') {
            total = total.saturating_add(i as u64);
            t = &t[i + 1..];
            match t.find(';') {
                Some(j) if j < 256 && !t[..j].starts_with('#') => {
                    let name = &t[..j];
                    total = total.saturating_add(if decls.contains_key(name) { expanded(name, decls, memo, depth) } else { j as u64 + 2 });
                    t = &t[j + 1..];
                }
                _ => total = total.saturating_add(1),
            }
        }
        total.saturating_add(t.len() as u64)
    }
    let mut memo = HashMap::new();
    if refs(body, &decls, &mut memo, 0) > max.saturating_add(body.len() as u64) {
        return Err(ERR_TOO_COMPLEX);
    }
    Ok(())
}

/// Nesting depth of the raw markup, before any parser builds anything (a bound for everything after it).
fn scan_depth(text: &str, max: u32) -> Result<(), i32> {
    let b = text.as_bytes();
    let find = |from: usize, pat: &[u8]| -> usize {
        b[from.min(b.len())..].windows(pat.len()).position(|w| w == pat).map(|p| from + p + pat.len()).unwrap_or(b.len())
    };
    let mut i = 0;
    let mut depth = 0u32;
    while i < b.len() {
        let Some(p) = b[i..].iter().position(|&c| c == b'<') else { break };
        let at = i + p;
        let rest = &b[at..];
        if rest.starts_with(b"<!--") {
            i = find(at + 4, b"-->");
        } else if rest.starts_with(b"<![CDATA[") {
            i = find(at + 9, b"]]>");
        } else if rest.starts_with(b"<?") {
            i = find(at + 2, b"?>");
        } else if rest.starts_with(b"<!") {
            let gt = find(at, b">");
            let open = find(at, b"[");
            i = if open < gt { find(open, b"]") } else { gt };
        } else if rest.starts_with(b"</") {
            depth = depth.saturating_sub(1);
            i = find(at, b">");
        } else {
            // a start tag: to its '>' outside quoted attribute values
            let mut j = at + 1;
            let mut quote = 0u8;
            while j < b.len() {
                let c = b[j];
                if quote != 0 {
                    if c == quote {
                        quote = 0;
                    }
                } else if c == b'"' || c == b'\'' {
                    quote = c;
                } else if c == b'>' {
                    break;
                }
                j += 1;
            }
            if j >= b.len() || b[j - 1] != b'/' {
                depth += 1;
                if depth > max {
                    return Err(ERR_TOO_COMPLEX);
                }
            }
            i = j + 1;
        }
    }
    Ok(())
}

/// Depth of the element tree, without recursion.
fn check_depth(doc: &roxmltree::Document, max: u32) -> Result<(), i32> {
    let mut stack = vec![(doc.root(), 0u32)];
    while let Some((n, d)) = stack.pop() {
        if d > max {
            return Err(ERR_TOO_COMPLEX);
        }
        for c in n.children().filter(|c| c.is_element()) {
            stack.push((c, d + 1));
        }
    }
    Ok(())
}

fn href<'a>(n: roxmltree::Node<'a, 'a>) -> Option<&'a str> {
    n.attribute((XLINK_NS, "href")).or_else(|| n.attribute("href"))
}

fn url_id(v: &str) -> Option<&str> {
    let v = v.trim();
    let inner = v.strip_prefix("url(")?.split(')').next()?.trim().trim_matches(|c| c == '"' || c == '\'');
    inner.strip_prefix('#')
}

/// Nodes the document instantiates once `<use>` references and markers are expanded (saturating).
fn check_expansion(doc: &roxmltree::Document, l: &Limits) -> Result<(), i32> {
    let mut ids: HashMap<&str, roxmltree::NodeId> = HashMap::new();
    for n in doc.descendants().filter(|n| n.is_element()) {
        if let Some(id) = n.attribute("id") {
            ids.entry(id).or_insert(n.id());
        }
    }
    struct Walk<'a, 'i> {
        doc: &'a roxmltree::Document<'i>,
        ids: HashMap<&'a str, roxmltree::NodeId>,
        memo: HashMap<roxmltree::NodeId, u64>,
        visiting: HashSet<roxmltree::NodeId>,
        max_depth: u32,
        failed: bool,
    }
    impl<'a, 'i> Walk<'a, 'i> {
        fn size(&mut self, id: roxmltree::NodeId, depth: u32) -> u64 {
            if let Some(&n) = self.memo.get(&id) {
                return n;
            }
            if depth > self.max_depth {
                self.failed = true;
                return u64::MAX / 4;
            }
            if !self.visiting.insert(id) {
                return 0;   // a cycle: usvg skips it
            }
            let node = self.doc.get_node(id).unwrap();
            let mut total = 1u64;
            for c in node.children().filter(|c| c.is_element()) {
                total = total.saturating_add(self.size(c.id(), depth + 1));
            }
            let tag = node.tag_name().name();
            if tag == "use" {
                if let Some(t) = href(node).and_then(|h| h.strip_prefix('#')).and_then(|h| self.ids.get(h).copied()) {
                    total = total.saturating_add(self.size(t, depth + 1));
                }
            }
            if matches!(tag, "path" | "line" | "polyline" | "polygon") {
                let mut markers = 0u64;
                for a in ["marker-start", "marker-mid", "marker-end"] {
                    if let Some(m) = node.attribute(a).and_then(url_id).and_then(|m| self.ids.get(m).copied()) {
                        markers = markers.saturating_add(self.size(m, depth + 1));
                    }
                }
                if node.attribute("style").map(|s| s.contains("marker")).unwrap_or(false) {
                    markers = markers.saturating_add(64);
                }
                if markers > 0 {
                    let pts = node.attribute("d").or_else(|| node.attribute("points")).unwrap_or("");
                    let vertices = pts.bytes().filter(|b| b.is_ascii_alphabetic() || *b == b',' || *b == b' ').count() as u64 / 2 + 2;
                    total = total.saturating_add(markers.saturating_mul(vertices));
                }
            }
            self.visiting.remove(&id);
            self.memo.insert(id, total);
            total
        }
    }
    let mut w = Walk { doc, ids, memo: HashMap::new(), visiting: HashSet::new(), max_depth: l.svg_max_depth, failed: false };
    let n = w.size(doc.root().id(), 0);
    if w.failed || n > l.svg_max_nodes as u64 {
        return Err(ERR_TOO_COMPLEX);
    }
    Ok(())
}

////////////////////////////////
// Natural size

fn parse_length(v: &str) -> Option<f32> {
    let v = v.trim();
    let end = v.find(|c: char| !(c.is_ascii_digit() || c == '.' || c == '-' || c == '+' || c == 'e' || c == 'E')).unwrap_or(v.len());
    // "1e" would swallow the unit "em": back off an exponent that has no digits after it
    let (num, unit) = if end > 0 && v[..end].ends_with(['e', 'E']) { (&v[..end - 1], &v[end - 1..]) } else { (&v[..end], &v[end..]) };
    let n: f32 = num.parse().ok()?;
    let k = match unit.trim().to_ascii_lowercase().as_str() {
        "" | "px" => 1.0,
        "pt" => 4.0 / 3.0,
        "pc" => 16.0,
        "in" => 96.0,
        "cm" => 96.0 / 2.54,
        "mm" => 96.0 / 25.4,
        "q" => 96.0 / 101.6,
        "em" => 16.0,
        "ex" => 8.0,
        _ => return None,   // percentages, auto: no natural size
    };
    let px = n * k;
    (px.is_finite() && px >= 0.0).then_some(px)
}

fn parse_view_box(v: &str) -> Option<[f32; 4]> {
    let mut it = v.split(|c: char| c.is_whitespace() || c == ',').filter(|s| !s.is_empty()).map(|s| s.parse::<f32>());
    let b = [it.next()?.ok()?, it.next()?.ok()?, it.next()?.ok()?, it.next()?.ok()?];
    (b[2] > 0.0 && b[3] > 0.0 && b.iter().all(|x| x.is_finite())).then_some(b)
}

fn parse_par(v: Option<&str>) -> Par {
    let mut par = Par { align: Some((0.5, 0.5)), slice: false };
    let Some(v) = v else { return par };
    for w in v.split_whitespace() {
        match w {
            "defer" => {}
            "none" => par.align = None,
            "meet" => par.slice = false,
            "slice" => par.slice = true,
            a if a.len() == 8 && a.starts_with('x') => {
                let f = |s: &str| match s {
                    "Min" => 0.0,
                    "Max" => 1.0,
                    _ => 0.5,
                };
                par.align = Some((f(&a[1..4]), f(&a[5..8])));
            }
            _ => {}
        }
    }
    par
}

/// The transform that fits `vb` into a `w` x `h` viewport.
fn fit(vb: [f32; 4], par: Par, w: f32, h: f32) -> Transform {
    let (sx, sy) = (w / vb[2], h / vb[3]);
    match par.align {
        None => Transform::from_row(sx, 0.0, 0.0, sy, -vb[0] * sx, -vb[1] * sy),
        Some((ax, ay)) => {
            let s = if par.slice { sx.max(sy) } else { sx.min(sy) };
            let tx = -vb[0] * s + ax * (w - vb[2] * s);
            let ty = -vb[1] * s + ay * (h - vb[3] * s);
            Transform::from_row(s, 0.0, 0.0, s, tx, ty)
        }
    }
}

////////////////////////////////
// Embedded images: data: URLs only, sizes checked from their headers

fn raster_size(d: &[u8]) -> Option<(u64, u64)> {
    let be32 = |i: usize| u32::from_be_bytes([d[i], d[i + 1], d[i + 2], d[i + 3]]) as u64;
    let le16 = |i: usize| u16::from_le_bytes([d[i], d[i + 1]]) as u64;
    if d.len() >= 24 && d.starts_with(b"\x89PNG") {
        return Some((be32(16), be32(20)));
    }
    if d.len() >= 10 && d.starts_with(b"GIF8") {
        return Some((le16(6), le16(8)));
    }
    if d.len() >= 30 && d.starts_with(b"RIFF") && &d[8..12] == b"WEBP" {
        let le24 = |i: usize| d[i] as u64 | (d[i + 1] as u64) << 8 | (d[i + 2] as u64) << 16;
        return match &d[12..16] {
            b"VP8 " => Some((le16(26) & 0x3FFF, le16(28) & 0x3FFF)),
            b"VP8L" => {
                let b = u32::from_le_bytes([d[21], d[22], d[23], d[24]]) as u64;
                Some(((b & 0x3FFF) + 1, ((b >> 14) & 0x3FFF) + 1))
            }
            b"VP8X" => Some((le24(24) + 1, le24(27) + 1)),
            _ => None,
        };
    }
    if d.len() >= 4 && d.starts_with(&[0xFF, 0xD8]) {
        let mut i = 2;
        while i + 9 < d.len() {
            if d[i] != 0xFF {
                return None;
            }
            let m = d[i + 1];
            if m == 0xFF {
                i += 1;
                continue;
            }
            if m == 0xD8 || m == 0x01 || (0xD0..=0xD7).contains(&m) {
                i += 2;
                continue;
            }
            let n = ((d[i + 2] as usize) << 8) | d[i + 3] as usize;
            if (0xC0..=0xCF).contains(&m) && m != 0xC4 && m != 0xC8 && m != 0xCC {
                let h = ((d[i + 5] as u64) << 8) | d[i + 6] as u64;
                let w = ((d[i + 7] as u64) << 8) | d[i + 8] as u64;
                return Some((w, h));
            }
            if n < 2 {
                return None;
            }
            i += 2 + n;
        }
    }
    None
}

type FontSource<'a> = dyn Fn() -> Result<Arc<fontdb::Database>, i32> + Sync + 'a;
type Cancellation<'a> = dyn Fn(bool) -> bool + Sync + 'a;

fn options<'a>(
    l: Limits,
    fontdb: Arc<fontdb::Database>,
    allow_nested: bool,
    fonts: &'a FontSource<'a>,
    cancelled: &'a Cancellation<'a>,
    nested_cancelled: &'a AtomicBool,
) -> Options<'a> {
    let mut o = Options::default();
    o.font_size = 16.0;   // CSS "medium"
    o.fontdb = fontdb;
    o.image_href_resolver = ImageHrefResolver {
        resolve_data: Box::new(move |mime: &str, data: Arc<Vec<u8>>, _opts: &Options| {
            if l.svg_data_images == 0 || nested_cancelled.load(Ordering::Relaxed) {
                return None;
            }
            if let Some((w, h)) = raster_size(&data) {
                check_size(w, h, &l).ok()?;
                return Some(match &data[..4] {
                    [0x89, b'P', ..] => ImageKind::PNG(data),
                    [b'G', b'I', ..] => ImageKind::GIF(data),
                    [b'R', b'I', ..] => ImageKind::WEBP(data),
                    _ => ImageKind::JPEG(data),
                });
            }
            let is_svg = mime == "image/svg+xml" || data.iter().take(512).any(|&b| b == b'<');
            if !is_svg || !allow_nested {
                return None;   // one level of SVG in SVG, as an image of an image
            }
            let text = std::str::from_utf8(&data).ok()?;
            match build(text, &l, false, fonts, cancelled) {
                Ok((tree, _)) => Some(ImageKind::SVG(tree)),
                // usvg can omit an invalid image, but cancellation invalidates the whole parse.
                Err(ERR_CANCELLED) => {
                    nested_cancelled.store(true, Ordering::Relaxed);
                    None
                }
                Err(_) => None,
            }
        }),
        // anything that is not a data: URL is an external resource: never loaded in an image
        resolve_string: Box::new(|_, _| None),
    };
    o
}

/// Every check, then usvg's tree, and the root element (for the natural size).
fn build(
    text: &str,
    l: &Limits,
    allow_nested: bool,
    fonts: &FontSource<'_>,
    cancelled: &Cancellation<'_>,
) -> Result<(Tree, RootAttrs), i32> {
    let text = text.strip_prefix('\u{feff}').unwrap_or(text);
    check_entities(text, l.svg_max_expansion)?;
    scan_depth(text, l.svg_max_depth)?;
    let xml_opt = roxmltree::ParsingOptions { allow_dtd: true, nodes_limit: l.svg_max_nodes.max(1), ..Default::default() };
    let doc = roxmltree::Document::parse_with_options(text, xml_opt).map_err(|e| match e {
        roxmltree::Error::NodesLimitReached | roxmltree::Error::EntityReferenceLoop(_) => ERR_TOO_COMPLEX,
        _ => ERR_CORRUPT,
    })?;
    check_depth(&doc, l.svg_max_depth)?;
    let root = doc.root_element();
    if root.tag_name().name() != "svg" || root.tag_name().namespace() != Some(SVG_NS) {
        return Err(ERR_CORRUPT);   // not an SVG document (an <svg> outside the SVG namespace is not one either)
    }
    check_expansion(&doc, l)?;
    let attrs = RootAttrs {
        width: root.attribute("width").and_then(parse_length),
        height: root.attribute("height").and_then(parse_length),
        view_box: root.attribute("viewBox").and_then(parse_view_box),
        par: parse_par(root.attribute("preserveAspectRatio")),
    };
    let has_text = l.svg_text != 0 && doc.descendants().any(|n| n.is_element() && matches!(n.tag_name().name(), "text" | "textPath" | "tspan"));
    let fontdb = if has_text {
        let database = fonts()?;
        // Discovery can finish for other requests after this request has been withdrawn.
        if cancelled(false) {
            return Err(ERR_CANCELLED);
        }
        database
    } else {
        NO_FONTS
            .get_or_init(|| Arc::new(fontdb::Database::new()))
            .clone()
    };
    let nested_cancelled = AtomicBool::new(false);
    let opt = options(*l, fontdb, allow_nested, fonts, cancelled, &nested_cancelled);
    let tree = Tree::from_xmltree(&doc, &opt);
    if nested_cancelled.load(Ordering::Relaxed) {
        return Err(ERR_CANCELLED);
    }
    let tree = tree.map_err(|e| match e {
        usvg::Error::ElementsLimitReached => ERR_TOO_COMPLEX,
        _ => ERR_CORRUPT,
    })?;
    Ok((tree, attrs))
}

struct RootAttrs {
    width: Option<f32>,
    height: Option<f32>,
    view_box: Option<[f32; 4]>,
    par: Par,
}

////////////////////////////////
// Cost

fn area(r: Option<usvg::Rect>, canvas: (f32, f32)) -> f64 {
    let Some(r) = r else { return 0.0 };
    let x0 = r.left().max(0.0);
    let y0 = r.top().max(0.0);
    let x1 = r.right().min(canvas.0);
    let y1 = r.bottom().min(canvas.1);
    if x1 <= x0 || y1 <= y0 {
        return 0.0;
    }
    ((x1 - x0) as f64) * ((y1 - y0) as f64)
}

/// Pixels touched drawing the tree at its own size, and its node count. Iterative (the tree may be deep).
fn cost(tree: &Tree) -> (f64, u64) {
    let canvas = (tree.size().width(), tree.size().height());
    let mut total = 0f64;
    let mut nodes = 0u64;
    let mut stack: Vec<&usvg::Group> = vec![tree.root()];
    let mut extra: Vec<&usvg::Group> = Vec::new();
    while let Some(g) = stack.pop() {
        nodes += 1;
        let layer = !g.filters().is_empty() || g.clip_path().is_some() || g.mask().is_some() || g.opacity().get() < 1.0 || g.isolate();
        if layer {
            total += area(g.abs_layer_bounding_box().map(|r| r.to_rect()), canvas);
        }
        for f in g.filters() {
            let region = area(Some(f.rect().to_rect().transform(g.abs_transform()).unwrap_or(f.rect().to_rect())), canvas);
            total += region * (f.primitives().len() as f64) * 4.0;
        }
        if let Some(c) = g.clip_path() {
            extra.push(c.root());
        }
        if let Some(m) = g.mask() {
            extra.push(m.root());
        }
        for n in g.children() {
            match n {
                Node::Group(c) => stack.push(c),
                Node::Path(p) => {
                    nodes += 1;
                    total += area(p.abs_stroke_bounding_box(), canvas).max(area(p.abs_bounding_box(), canvas));
                }
                Node::Image(i) => {
                    nodes += 1;
                    total += area(Some(i.abs_bounding_box()), canvas);
                    if let ImageKind::SVG(t) = i.kind() {
                        let (c, n) = cost(t);
                        total += c;
                        nodes += n;
                    }
                }
                Node::Text(t) => {
                    nodes += 1;
                    stack.push(t.flattened());
                }
            }
        }
        if stack.is_empty() {
            if let Some(e) = extra.pop() {
                stack.push(e);
            }
        }
    }
    (total + nodes as f64 * 64.0, nodes)
}

////////////////////////////////

pub fn parse(
    bytes: &[u8],
    l: &Limits,
    info: &mut Info,
    cancelled: &Cancellation<'_>,
) -> Result<Doc, i32> {
    if cancelled(false) {
        return Err(ERR_CANCELLED);
    }
    if bytes.starts_with(&[0x1f, 0x8b]) {
        return Err(ERR_UNSUPPORTED);   // gzip without Content-Encoding: browsers refuse it too
    }
    let text = std::str::from_utf8(bytes).map_err(|_| ERR_CORRUPT)?;
    let (tree, a) = build(text, l, true, &|| system_fonts(cancelled), cancelled)?;
    let (c, nodes) = cost(&tree);
    if nodes > l.svg_max_nodes as u64 {
        return Err(ERR_TOO_COMPLEX);
    }
    let size = (tree.size().width(), tree.size().height());
    *info = Info { frames: 1, plays: 1, has_alpha: 1, bit_depth: 8, ..Default::default() };
    let ratio = match (a.view_box, a.width, a.height) {
        (Some(vb), _, _) => vb[2] / vb[3],
        (None, Some(w), Some(h)) if w > 0.0 && h > 0.0 => w / h,
        _ => 0.0,
    };
    info.svg_ratio = ratio;
    if let Some(w) = a.width {
        info.svg_has_w = 1;
        info.svg_w = w;
    }
    if let Some(h) = a.height {
        info.svg_has_h = 1;
        info.svg_h = h;
    }
    // a size for whoever needs one (probes, scripts): the natural size, completed by the ratio, else 300 x 150
    let (w, h) = match (a.width, a.height) {
        (Some(w), Some(h)) => (w, h),
        (Some(w), None) if ratio > 0.0 => (w, w / ratio),
        (None, Some(h)) if ratio > 0.0 => (h * ratio, h),
        (None, None) if ratio > 0.0 => {
            if ratio >= 2.0 { (300.0, 300.0 / ratio) } else { (150.0 * ratio, 150.0) }
        }
        (Some(w), None) => (w, 150.0),
        (None, Some(h)) => (300.0, h),
        _ => (300.0, 150.0),
    };
    info.width = (w.ceil() as u32).max(1);
    info.height = (h.ceil() as u32).max(1);
    // The caller can cache the validated document even if it skips rasterization.
    Ok(Doc { tree, view_box: a.view_box, par: a.par, size, cost: c })
}

pub fn render(d: &Doc, l: &Limits, w: u32, h: u32, out: &mut [u8]) -> Result<(), i32> {
    check_size(w as u64, h as u64, l)?;
    let (sw, sh) = d.size;
    let vb = d.view_box.unwrap_or([0.0, 0.0, sw, sh]);
    let par = if d.view_box.is_some() { d.par } else { Par { align: Some((0.5, 0.5)), slice: false } };
    let into_target = fit(vb, par, w as f32, h as f32);
    let from_size = fit(vb, par, sw, sh).invert().ok_or(ERR_CORRUPT)?;
    let ts = into_target.pre_concat(from_size);
    let k = (ts.sx.abs() as f64 * ts.sy.abs() as f64).max(ts.kx.abs() as f64 * ts.ky.abs() as f64).max(1e-6);
    if d.cost * k > l.svg_max_render_cost as f64 {
        return Err(ERR_TOO_COMPLEX);
    }
    out.fill(0);
    let mut pm = PixmapMut::from_bytes(out, w, h).ok_or(ERR_TOO_MUCH_MEMORY)?;
    resvg::render(&d.tree, ts, &mut pm);
    scale::unpremultiply(out);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn limits() -> Limits {
        Limits {
            max_dimension: 4096, max_frames: 1, max_pixels: 1 << 24, max_image_bytes: 1 << 24, min_delay_ms: 0, default_delay_ms: 0,
            first_frame_only: 1, color_manage: 0, svg_text: 1, svg_data_images: 0, svg_max_nodes: 10_000, svg_max_depth: 64,
            svg_max_expansion: 1 << 20, svg_max_render_cost: u64::MAX, target_w: 0, target_h: 0,
        }
    }

    // The outer document has no text, so only the embedded document asks for fonts.
    // A one-pixel rectangle keeps the image non-empty even without fonts.
    const EMBEDDED_SVG: &str = concat!(
        r#"<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1">"#,
        r#"<image id="embedded" width="1" height="1" href="data:image/svg+xml,"#,
        "%3Csvg%20xmlns='http://www.w3.org/2000/svg'%20width='1'%20height='1'%3E",
        "%3Crect%20width='1'%20height='1'/%3E",
        "%3Ctext%20id='label'%20font-family='Roboto'%3Ea%3C/text%3E%3C/svg%3E",
        r#""/></svg>"#,
    );

    #[test]
    fn nested_svg_cancellation_reaches_the_outer_parse() {
        let mut limits = limits();
        limits.svg_data_images = 1;
        let result = build(EMBEDDED_SVG, &limits, true, &|| Err(ERR_CANCELLED), &|_| false);
        assert!(matches!(result, Err(ERR_CANCELLED)));
    }

    #[test]
    fn withdrawn_svg_leaves_the_complete_font_database_for_the_next_request() {
        let text_svg = concat!(
            r#"<svg xmlns="http://www.w3.org/2000/svg">"#,
            r#"<text id="label" font-family="Roboto">a</text></svg>"#,
        );
        let mut limits = limits();
        limits.svg_data_images = 1;
        for (svg, embedded) in [(text_svg, false), (EMBEDDED_SVG, true)] {
            let cache = windows_fonts::FontCache::new();
            let withdrawn = AtomicBool::new(false);
            let cancelled = |collecting: bool| !collecting && withdrawn.load(Ordering::Relaxed);
            let discover = || {
                cache.get(&cancelled, || {
                    let mut database = fontdb::Database::new();
                    database.load_font_data(include_bytes!("../tests/fonts/roboto.ttf").to_vec());
                    // Finish shared discovery even though this request no longer needs it.
                    withdrawn.store(true, Ordering::Relaxed);
                    assert!(!cancelled(true));
                    Ok(database)
                })
            };
            let result = build(svg, &limits, true, &discover, &cancelled);
            assert!(matches!(result, Err(ERR_CANCELLED)), "embedded: {embedded}");
            let reused = || cache.get(&|_| false, || panic!("reload after publication"));
            let (tree, _) = build(svg, &limits, true, &reused, &|_| false).unwrap();
            let text_tree = if embedded {
                let Some(Node::Group(group)) = tree.node_by_id("embedded") else {
                    panic!("missing embedded image group");
                };
                let [Node::Image(image)] = group.children() else {
                    panic!("missing embedded image");
                };
                let ImageKind::SVG(nested_tree) = image.kind() else {
                    panic!("embedded image is not SVG");
                };
                nested_tree
            } else {
                &tree
            };
            assert!(matches!(text_tree.node_by_id("label"), Some(Node::Text(_))));
        }
    }

    #[test]
    fn complete_svg_can_be_kept_when_the_request_is_withdrawn() {
        let svg = br#"<svg xmlns="http://www.w3.org/2000/svg"><rect width="1" height="1"/></svg>"#;
        let withdrawn = AtomicBool::new(false);
        // Withdraw directly after admission. This document has no shared font acquisition.
        let cancelled = |_| withdrawn.swap(true, Ordering::Relaxed);
        let mut info = Info::default();
        let document = parse(svg, &limits(), &mut info, &cancelled);
        assert!(withdrawn.load(Ordering::Relaxed));
        assert!(document.is_ok(), "keep the validated document for later requests");
    }

    // A generic family is the one the system configures (fontconfig), not a Windows font that Linux does not have: text
    // in monospace, sans-serif or serif is drawn. (Diagrams that name Consolas, Menlo and then monospace had no text.)
    #[test]
    #[cfg(target_os = "linux")]
    fn text_in_a_generic_family_is_drawn() {
        for family in ["monospace", "sans-serif", "serif", "Consolas, Menlo, monospace"] {
            let svg = format!(r#"<svg xmlns="http://www.w3.org/2000/svg" width="200" height="40"><text x="4" y="30" font-size="24" font-family="{family}" fill="black">Wren 0:00</text></svg>"#);
            let l = limits();
            let mut info = Info::default();
            let d = parse(svg.as_bytes(), &l, &mut info, &|_| false).expect("parses");
            let mut px = vec![0u8; 200 * 40 * 4];
            render(&d, &l, 200, 40, &mut px).expect("renders");
            let inked = px.chunks(4).filter(|p| p[3] > 0).count();
            assert!(inked > 100, "{family}: {inked} pixels drawn");
        }
    }
}
