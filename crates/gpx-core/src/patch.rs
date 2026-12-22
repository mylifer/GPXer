//! Yerinde düzenlenen GPX'i özgün dosyayı koruyarak yazma. Nokta taşıma,
//! silme, yükseklik düzeltme ve yola oturtma yalnızca iz noktalarını
//! değiştirir; dosyanın geri kalanı (açıklama, bağlantı, simge, tür, işaret
//! noktaları, rotalar, ad alanları, nokta eklentileri) olduğu gibi kalır.
//!
//! - Nokta sayısı değişmeyen segmentte her `<trkpt>` yerinde yamanır (yalnızca
//!   değişen enlem/boylam, yükseklik, zaman).
//! - Noktaları silinen segmentte kalanların özgün metni korunur.
//! - Geometrisi baştan değişen segment (yola oturtma) yeniden yazılır.
//!
//! Dosyanın yapısı beklenenle eşleşmezse `None`: çağıran baştan yazar.

use crate::parse::{is_cut_off, parse_gpx, read_lat_lon, Gpx, Point, Track};
use crate::primary_segments;
use crate::write::{format_time, point};
use quick_xml::events::Event;
use quick_xml::Reader;

/// Bir noktanın özgün metindeki bayt aralığı.
type Span = (usize, usize);

/// Asıl segmentlerdeki nokta (`<trkpt>`; `route` ise `<rtept>`) aralıkları,
/// belge sırasıyla. Boş segmentler ve konumu okunamayan noktalar atlanır:
/// ayrıştırıcı da onları atar. Yarım dosyada kapanmamış son nokta alınmaz.
fn point_spans(text: &str, route: bool) -> Option<Vec<Vec<Span>>> {
    let (outer, seg_tag, pt_tag): (&[u8], &[u8], &[u8]) = if route {
        (b"rte", b"rte", b"rtept")
    } else {
        (b"trk", b"trkseg", b"trkpt")
    };
    let mut r = Reader::from_str(text);
    r.config_mut().allow_dangling_amp = true;
    let mut segs: Vec<Vec<Span>> = Vec::new();
    let mut inside = false;
    let mut cur: Option<Vec<Span>> = None;
    // Açık nokta: başı ve konumu geçerli mi.
    let mut open: Option<(usize, bool)> = None;
    let mut depth_in_pt = 0usize;
    loop {
        let before = r.buffer_position() as usize;
        let ev = match r.read_event() {
            Ok(e) => e,
            // Yarım dosya: ayrıştırıcı da burada keser.
            Err(e) if is_cut_off(&e) => Event::Eof,
            Err(_) => return None,
        };
        let after = r.buffer_position() as usize;
        match ev {
            Event::Eof => {
                segs.extend(cur.take().filter(|c| !c.is_empty()));
                break;
            }
            Event::Start(e) => {
                if open.is_some() {
                    depth_in_pt += 1;
                    continue;
                }
                let name = e.local_name();
                let n = name.as_ref();
                if n == outer {
                    inside = true;
                }
                if n == seg_tag && inside {
                    cur = Some(Vec::new());
                } else if n == pt_tag && cur.is_some() {
                    open = Some((before, read_lat_lon(&e).is_some()));
                    depth_in_pt = 0;
                }
            }
            Event::Empty(e) => {
                if open.is_none() && e.local_name().as_ref() == pt_tag && read_lat_lon(&e).is_some()
                {
                    if let Some(c) = cur.as_mut() {
                        c.push((before, after));
                    }
                }
            }
            Event::End(e) => {
                let name = e.local_name();
                let n = name.as_ref();
                if let Some((start, valid)) = open {
                    if depth_in_pt > 0 {
                        depth_in_pt -= 1;
                    } else if n == pt_tag {
                        if valid {
                            cur.as_mut()?.push((start, after));
                        }
                        open = None;
                    }
                    continue;
                }
                if n == seg_tag {
                    segs.extend(cur.take().filter(|c| !c.is_empty()));
                }
                if n == outer {
                    inside = false;
                }
            }
            _ => {}
        }
    }
    Some(segs)
}

/// Başlangıç etiketindeki bir özniteliğin değerini değiştirir.
fn set_attr(tag: &str, name: &str, value: &str) -> Option<String> {
    let bytes = tag.as_bytes();
    let mut i = 0;
    while let Some(off) = tag[i..].find(name) {
        let at = i + off;
        let before_ok = at > 0 && bytes[at - 1].is_ascii_whitespace();
        let rest = &tag[at + name.len()..];
        let eq = rest.trim_start();
        if before_ok && eq.starts_with('=') {
            let after_eq = eq[1..].trim_start();
            let q = after_eq.chars().next()?;
            if q == '"' || q == '\'' {
                let val_start = tag.len() - after_eq.len() + 1;
                let val_end = val_start + after_eq[1..].find(q)?;
                return Some(format!("{}{}{}", &tag[..val_start], value, &tag[val_end..]));
            }
        }
        i = at + name.len();
    }
    None
}

/// Noktanın (özgün metin) bir alt öğesinin değerini değiştirir, ekler ya da
/// kaldırır. `<trkpt .../>` gerekirse açılır.
fn set_child(pt: &str, child: &str, value: Option<&str>) -> Option<String> {
    let self_closing = pt.trim_end().ends_with("/>") && !pt.contains("</");
    let open_end = pt.find('>')? + 1;
    let (head, body, tail) = if self_closing {
        let h = pt[..pt.rfind("/>")?].trim_end();
        let name = h[1..].split(char::is_whitespace).next()?;
        (format!("{h}>"), String::new(), format!("</{name}>"))
    } else {
        let close = pt.rfind("</")?;
        (
            pt[..open_end].to_owned(),
            pt.get(open_end..close)?.to_owned(),
            pt[close..].to_owned(),
        )
    };
    // Önekli (gpx:ele) ya da öneksiz alt öğe.
    let find_open = |b: &str| -> Option<(usize, String)> {
        let mut i = 0;
        while let Some(off) = b[i..].find('<') {
            let at = i + off;
            let name: String = b[at + 1..]
                .chars()
                .take_while(|c| !c.is_whitespace() && *c != '>' && *c != '/')
                .collect();
            if name.rsplit(':').next() == Some(child) && !name.starts_with('/') {
                return Some((at, name));
            }
            i = at + 1;
        }
        None
    };
    let new_body = match (find_open(&body), value) {
        (Some((at, name)), v) => {
            let close_tag = format!("</{name}>");
            let start_end = at + body[at..].find('>')? + 1;
            let end = if body[at..start_end].ends_with("/>") {
                start_end
            } else {
                start_end + body[start_end..].find(&close_tag)? + close_tag.len()
            };
            match v {
                Some(v) => format!("{}<{name}>{v}</{name}>{}", &body[..at], &body[end..]),
                None => format!("{}{}", &body[..at], &body[end..]),
            }
        }
        (None, Some(v)) => {
            // Noktanın öneki (gpx:trkpt) alt öğeye de yazılır.
            let tag = head[1..]
                .split(|c: char| c.is_whitespace() || c == '>')
                .next()?;
            let name = match tag.rsplit_once(':') {
                Some((prefix, _)) => format!("{prefix}:{child}"),
                None => child.to_owned(),
            };
            format!("<{name}>{v}</{name}>{body}")
        }
        (None, None) => body,
    };
    Some(format!("{head}{new_body}{tail}"))
}

/// Özgün noktanın metnini yeni değerlere göre yamar (değişmeyen alanlara
/// dokunmaz).
fn patch_point(raw: &str, old: &Point, new: &Point) -> Option<String> {
    let mut s = raw.to_owned();
    if old.lat != new.lat || old.lon != new.lon {
        let tag_end = s.find('>')?;
        let tag = &s[..tag_end];
        let tag = set_attr(tag, "lat", &new.lat.to_string())?;
        let tag = set_attr(&tag, "lon", &new.lon.to_string())?;
        s = format!("{tag}{}", &s[tag_end..]);
    }
    if old.ele != new.ele {
        s = set_child(&s, "ele", new.ele.map(|e| e.to_string()).as_deref())?;
    }
    if old.time != new.time {
        s = set_child(&s, "time", new.time.map(format_time).as_deref())?;
    }
    Some(s)
}

/// `new` ile `old`'un aynı noktaları sırayla içerip içermediği (yalnızca silme).
fn only_removed(old: &[Point], new: &[Point]) -> bool {
    let mut it = old.iter();
    new.iter().all(|p| it.any(|q| q == p))
}

/// Özgün segmentlerin yeni kayıttaki karşılıkları. Bütün noktaları silinen
/// segment (kayıtta artık yok) boş sayılır; eşleştirilemezse `None`.
fn align<'a>(old: &[Track], new: &'a [Track]) -> Option<Vec<&'a [Point]>> {
    if old.len() != new.len() {
        return None;
    }
    let mut out = Vec::new();
    for (o, n) in old.iter().zip(new) {
        if o.segments.len() == n.segments.len() {
            out.extend(n.segments.iter().map(Vec::as_slice));
            continue;
        }
        let mut rest = n.segments.iter().peekable();
        for seg in &o.segments {
            match rest.next_if(|m| only_removed(seg, m)) {
                Some(m) => out.push(m.as_slice()),
                None => out.push(&[]),
            }
        }
        if rest.next().is_some() {
            return None;
        }
    }
    Some(out)
}

/// `new`, özgün dosya `text` üzerine yamanmış olarak; yapı eşleşmezse `None`.
/// İzsiz dosyada rota noktaları yamanır.
pub fn patch_gpx(text: &str, new: &Gpx) -> Option<String> {
    // Baştaki BOM atılır: okuyucunun bayt konumlarını kaydırır.
    let text = text.strip_prefix('\u{feff}').unwrap_or(text);
    let old = parse_gpx(text.as_bytes()).ok()?;
    let route = old.tracks.is_empty();
    let (old_main, new_main) = if route {
        (&old.routes, &new.routes)
    } else {
        (&old.tracks, &new.tracks)
    };
    // Yalnızca asıl noktalar değişmiş olmalı.
    if new_main.is_empty()
        || route != new.tracks.is_empty()
        || (!route && old.routes != new.routes)
        || old.waypoints != new.waypoints
        || old.name != new.name
    {
        return None;
    }
    let spans = point_spans(text, route)?;
    let old_segs: Vec<&Vec<Point>> = old_main.iter().flat_map(|t| t.segments.iter()).collect();
    let new_segs = align(old_main, new_main)?;
    if spans.len() != old_segs.len() || spans.iter().zip(&old_segs).any(|(s, o)| s.len() != o.len())
    {
        return None;
    }
    let mut out = String::with_capacity(text.len());
    let mut pos = 0;
    for ((sp, o), n) in spans.iter().zip(&old_segs).zip(&new_segs) {
        let raw = |i: usize| &text[sp[i].0..sp[i].1];
        if o.len() == n.len() {
            for i in 0..o.len() {
                out.push_str(&text[pos..sp[i].0]);
                if o[i] == n[i] {
                    out.push_str(raw(i));
                } else {
                    out.push_str(&patch_point(raw(i), &o[i], &n[i])?);
                }
                pos = sp[i].1;
            }
        } else if only_removed(o, n) {
            // Silinen noktalar önlerindeki girintiyle çıkarılır; kalanların ve
            // aralarındaki her şeyin (açıklamalar) özgün metni korunur.
            let mut j = 0;
            for (i, p) in o.iter().enumerate() {
                if n.get(j) == Some(p) {
                    out.push_str(&text[pos..sp[i].1]);
                    j += 1;
                } else {
                    out.push_str(text[pos..sp[i].0].trim_end());
                }
                pos = sp[i].1;
            }
        } else {
            // Geometri baştan değişti (yola oturtma): segment yeniden yazılır.
            out.push_str(&text[pos..sp[0].0]);
            let mut seg = String::new();
            for p in n.iter() {
                point(&mut seg, if route { "rtept" } else { "trkpt" }, p, None, "");
            }
            out.push_str(seg.trim_end());
            pos = sp[sp.len() - 1].1;
        }
    }
    out.push_str(&text[pos..]);
    // Güvenlik: yamalı dosya yeniden okunduğunda tam olarak istenen noktalar.
    let check = parse_gpx(out.as_bytes()).ok()?;
    let got = primary_segments(&check);
    let want = primary_segments(new);
    let same = |a: &Point, b: &Point| {
        a.lat == b.lat && a.lon == b.lon && a.time == b.time && a.ele == b.ele
    };
    (check.tracks.is_empty() == route
        && got.iter().map(|s| s.len()).sum::<usize>()
            == want.iter().map(|s| s.len()).sum::<usize>()
        && got
            .iter()
            .flat_map(|s| s.iter())
            .zip(want.iter().flat_map(|s| s.iter()))
            .all(|(a, b)| same(a, b)))
    .then_some(out)
}
