//! Kırpma, bölme ve birleştirmede özgün GPX metnini koruma. Yeni kayıt baştan
//! yazılırsa yalnızca konum, yükseklik, zaman ve sensörler kalır; iz
//! açıklaması ve türü, bağlantılar, işaret noktalarının açıklama ve simgeleri,
//! uydu sayısı, hdop gibi nokta alanları ve eklentiler kaybolurdu. Burada yeni
//! kayıt özgün dosyaların öğe metinlerinden kurulur.
//!
//! Sonuç yeniden okunup [`crate::ops`]'un ürettiği kayıtla karşılaştırılır;
//! yapı beklenenle eşleşmezse `None`: çağıran baştan yazar.

use crate::parse::{parse_gpx, Gpx};
use crate::write::{esc, format_time};
use quick_xml::events::Event;
use quick_xml::Reader;

/// Bir öğenin özgün metindeki bayt konumları. Kendiliğinden kapanan öğede
/// `open_end == close_start == end`.
#[derive(Clone, Copy)]
struct Node {
    start: usize,
    open_end: usize,
    close_start: usize,
    end: usize,
}

type Kids = Vec<(Vec<u8>, Node)>;

fn local(n: &[u8]) -> &[u8] {
    n.rsplit(|&c| c == b':').next().unwrap_or(n)
}

/// Öğenin doğrudan alt öğeleri (önek atılmış adlarıyla).
fn children(text: &str, node: Node) -> Option<Kids> {
    let base = node.open_end;
    let mut r = Reader::from_str(&text[base..node.close_start]);
    r.config_mut().allow_dangling_amp = true;
    let mut out = Vec::new();
    let mut depth = 0usize;
    let mut cur: Option<(Vec<u8>, usize, usize)> = None;
    loop {
        let before = base + r.buffer_position() as usize;
        let ev = r.read_event().ok()?;
        let after = base + r.buffer_position() as usize;
        match ev {
            Event::Eof => break,
            Event::Start(e) => {
                if depth == 0 {
                    cur = Some((local(e.name().as_ref()).to_vec(), before, after));
                }
                depth += 1;
            }
            Event::Empty(e) if depth == 0 => {
                let n = Node {
                    start: before,
                    open_end: after,
                    close_start: after,
                    end: after,
                };
                out.push((local(e.name().as_ref()).to_vec(), n));
            }
            Event::End(_) => {
                depth = depth.checked_sub(1)?;
                if depth == 0 {
                    let (name, start, open_end) = cur.take()?;
                    let n = Node {
                        start,
                        open_end,
                        close_start: before,
                        end: after,
                    };
                    out.push((name, n));
                }
            }
            _ => {}
        }
    }
    (depth == 0).then_some(out)
}

/// Öğenin hemen önündeki boşluk (girinti).
fn indent(text: &str, at: usize) -> &str {
    let head = &text[..at];
    &head[head.trim_end().len()..]
}

fn named<'a>(kids: &'a Kids, name: &[u8]) -> impl Iterator<Item = Node> + 'a {
    let name = name.to_vec();
    kids.iter()
        .filter(move |(n, _)| *n == name)
        .map(|(_, k)| *k)
}

struct Trk {
    node: Node,
    kids: Kids,
    /// Noktalı segmentlerin `<trkpt>`'leri (ayrıştırıcı boşları atar).
    segs: Vec<Vec<Node>>,
}

struct Doc<'a> {
    text: &'a str,
    root: Node,
    kids: Kids,
    /// Noktalı izler (ayrıştırıcı boşları atar).
    trks: Vec<Trk>,
    old: Gpx,
}

impl<'a> Doc<'a> {
    /// Yapısı ayrıştırılan kayıtla birebir eşleşen, izli bir belge.
    fn read(text: &'a str) -> Option<Self> {
        // Baştaki BOM atılır (yeni dosya onsuz yazılır).
        let text = text.strip_prefix('\u{feff}').unwrap_or(text);
        let old = parse_gpx(text.as_bytes()).ok()?;
        let whole = Node {
            start: 0,
            open_end: 0,
            close_start: text.len(),
            end: text.len(),
        };
        let (root_name, root) = {
            let top = children(text, whole)?;
            let (_, root) = top.into_iter().find(|(n, _)| n == b"gpx")?;
            (
                text[root.start + 1..root.open_end]
                    .split(|c: char| c.is_whitespace() || c == '>' || c == '/')
                    .next()?
                    .to_owned(),
                root,
            )
        };
        // Önekli GPX öğelerine (gpx:trk) eklenecek öneksiz ad yanlış ad
        // alanına düşerdi.
        if root_name.contains(':') || root.open_end == root.end {
            return None;
        }
        let kids = children(text, root)?;
        let mut trks = Vec::new();
        for t in named(&kids, b"trk") {
            let tk = children(text, t)?;
            let mut segs = Vec::new();
            for s in named(&tk, b"trkseg") {
                let pts: Vec<Node> = named(&children(text, s)?, b"trkpt").collect();
                if !pts.is_empty() {
                    segs.push(pts);
                }
            }
            if !segs.is_empty() {
                trks.push(Trk {
                    node: t,
                    kids: tk,
                    segs,
                });
            }
        }
        // İzsiz belgeden yalnızca işaret noktaları taşınabilir (rotalar
        // birleştirmede ize dönüşür).
        let fits = (!old.tracks.is_empty() || old.routes.is_empty())
            && old.tracks.len() == trks.len()
            && old.tracks.iter().zip(&trks).all(|(o, t)| {
                o.segments.len() == t.segs.len()
                    && o.segments
                        .iter()
                        .zip(&t.segs)
                        .all(|(a, b)| a.len() == b.len())
            })
            && named(&kids, b"wpt").count() == old.waypoints.len();
        fits.then_some(Doc {
            text,
            root,
            kids,
            trks,
            old,
        })
    }

    fn el(&self, n: Node) -> &'a str {
        &self.text[n.start..n.end]
    }

    /// Öğe, önündeki girintiyle.
    fn with_indent(&self, n: Node) -> String {
        format!("{}{}", indent(self.text, n.start), self.el(n))
    }

    /// Doğrudan alt öğelerin ilkinin girintisi.
    fn kid_indent(&self, kids: &Kids, fallback: &str) -> String {
        kids.first()
            .map(|(_, k)| indent(self.text, k.start).to_owned())
            .unwrap_or_else(|| fallback.to_owned())
    }
}

fn tag(name: &str, value: &str) -> String {
    format!("<{name}>{value}</{name}>")
}

/// `node` öğesinin metni; `edits` (ad, yeni öğe metni, önüne eklenecek
/// öğeler) doğrudan alt öğeleri değiştirir ya da ekler. Önüne eklenecek
/// öğelerden biri yoksa sona eklenir; `*` en başa demektir.
fn edit_element(
    text: &str,
    node: Node,
    kids: &Kids,
    edits: &[(&str, String, &[&str])],
    fallback_indent: &str,
) -> String {
    let ind = kids
        .first()
        .map(|(_, k)| indent(text, k.start))
        .unwrap_or(fallback_indent);
    let mut out = String::new();
    let mut done = vec![false; edits.len()];
    if node.open_end == node.end {
        // <metadata/>: açılır.
        let head = text[node.start..node.end - 2].trim_end();
        let name = head[1..].split(char::is_whitespace).next().unwrap_or("");
        out.push_str(head);
        out.push('>');
        for (_, v, _) in edits {
            out.push_str(ind);
            out.push_str(v);
        }
        out.push_str(&format!("</{name}>"));
        return out;
    }
    out.push_str(&text[node.start..node.open_end]);
    let mut prev = node.open_end;
    let present = |name: &str| kids.iter().any(|(n, _)| n == name.as_bytes());
    for (i, (kname, k)) in kids.iter().enumerate() {
        for (e, (name, v, before)) in edits.iter().enumerate() {
            let here = before.contains(&"*") && i == 0
                || before.iter().any(|b| b.as_bytes() == kname.as_slice());
            if !done[e] && !present(name) && here {
                out.push_str(ind);
                out.push_str(v);
                done[e] = true;
            }
        }
        match edits
            .iter()
            .position(|(name, _, _)| name.as_bytes() == kname.as_slice())
        {
            _ if is_bounds(kname) => {}
            Some(e) if !done[e] => {
                out.push_str(&text[prev..k.start]);
                out.push_str(&edits[e].1);
                done[e] = true;
            }
            _ => out.push_str(&text[prev..k.end]),
        }
        prev = k.end;
    }
    for (e, (_, v, _)) in edits.iter().enumerate() {
        if !done[e] {
            out.push_str(ind);
            out.push_str(v);
        }
    }
    out.push_str(&text[prev..node.end]);
    out
}

/// Dosyanın sınır kutusu: noktalar değişince yanlış kalır.
fn is_bounds(name: &[u8]) -> bool {
    name == b"bounds"
}

/// Kaydın adı ve zamanı (metadata; GPX 1.0'da kökte).
fn name_time_edits(new: &Gpx) -> Vec<(&'static str, String, &'static [&'static str])> {
    let mut edits = Vec::new();
    if let Some(n) = &new.name {
        edits.push(("name", tag("name", &esc(n)), &["*"][..]));
    }
    if let Some(t) = new.time {
        edits.push((
            "time",
            tag("time", &format_time(t)),
            &["keywords", "bounds", "extensions"][..],
        ));
    }
    edits
}

fn verified(out: String, new: &Gpx) -> Option<String> {
    let got = parse_gpx(out.as_bytes()).ok()?;
    (got.name == new.name
        && got.time == new.time
        && got.tracks == new.tracks
        && got.routes == new.routes
        && got.waypoints == new.waypoints)
        .then_some(out)
}

/// [`crate::ops::trim`] ya da [`crate::ops::split`] sonucu `new`, özgün dosya
/// `text`'in `[start, end]` noktalarından kurulmuş olarak.
pub fn slice(text: &str, start: usize, end: usize, new: &Gpx) -> Option<String> {
    let d = Doc::read(text)?;
    if d.trks.is_empty() {
        return None;
    }
    // Kalan işaret noktaları sırayla eşleşmeli.
    let mut keep_wpt = Vec::with_capacity(d.old.waypoints.len());
    let mut j = 0;
    for w in &d.old.waypoints {
        let keep = j < new.waypoints.len() && new.waypoints[j] == *w;
        j += usize::from(keep);
        keep_wpt.push(keep);
    }
    if j != new.waypoints.len() {
        return None;
    }
    // Aralıktaki noktalar; segment sınırları korunur, izler tek ize toplanır.
    let mut segs: Vec<Vec<Node>> = Vec::new();
    // Açıklama ve tür, aralığın başladığı izinkilerdir.
    let mut head: Option<&Trk> = None;
    let mut k = 0;
    for (t, seg) in d
        .trks
        .iter()
        .flat_map(|t| t.segs.iter().map(move |s| (t, s)))
    {
        let part: Vec<Node> = seg
            .iter()
            .enumerate()
            .filter(|(i, _)| (start..=end).contains(&(k + i)))
            .map(|(_, p)| *p)
            .collect();
        k += seg.len();
        if !part.is_empty() {
            head.get_or_insert(t);
            segs.push(part);
        }
    }

    let text = d.text;
    let root_ind = d.kid_indent(&d.kids, "\n  ");
    let mut out = String::with_capacity(text.len());
    out.push_str(&text[..d.root.open_end]);
    let has_meta = named(&d.kids, b"metadata").next().is_some();
    let gpx10_name = !has_meta && named(&d.kids, b"name").next().is_some();
    let edits = name_time_edits(new);
    if !has_meta && !gpx10_name && !edits.is_empty() {
        out.push_str(&root_ind);
        out.push_str("<metadata>");
        for (_, v, _) in &edits {
            out.push_str(v);
        }
        out.push_str("</metadata>");
    }
    let first_trk = d.trks[0].node.start;
    let mut wpt = 0;
    for (name, k) in &d.kids {
        match name.as_slice() {
            b"metadata" => {
                out.push_str(indent(text, k.start));
                let mk = children(text, *k)?;
                out.push_str(&edit_element(text, *k, &mk, &edits, &root_ind));
            }
            b"name" if gpx10_name => {
                out.push_str(indent(text, k.start));
                out.push_str(&edits.iter().find(|e| e.0 == "name")?.1);
                if named(&d.kids, b"time").next().is_none() {
                    if let Some(e) = edits.iter().find(|e| e.0 == "time") {
                        out.push_str(indent(text, k.start));
                        out.push_str(&e.1);
                    }
                }
            }
            b"time" if gpx10_name => {
                out.push_str(indent(text, k.start));
                match edits.iter().find(|e| e.0 == "time") {
                    Some(e) => out.push_str(&e.1),
                    None => out.push_str(d.el(*k)),
                }
            }
            b"wpt" => {
                if keep_wpt[wpt] {
                    out.push_str(&d.with_indent(*k));
                }
                wpt += 1;
            }
            b"rte" => {
                if !new.routes.is_empty() {
                    out.push_str(&d.with_indent(*k));
                }
            }
            b"trk" => {
                if k.start == first_trk {
                    out.push_str(indent(text, k.start));
                    out.push_str(&new_track(&d, head?, new, &segs)?);
                }
            }
            // GPX 1.0'da sınır kutusu köktedir.
            b"bounds" => {}
            _ => out.push_str(&d.with_indent(*k)),
        }
    }
    out.push_str(indent(text, d.root.close_start));
    out.push_str(&text[d.root.close_start..]);
    verified(out, new)
}

/// `t` izinin başlığı (açıklama, tür, bağlantılar, eklentiler) ve yeni adıyla,
/// `segs` noktalarından bir iz.
fn new_track(d: &Doc, t: &Trk, new: &Gpx, segs: &[Vec<Node>]) -> Option<String> {
    let text = d.text;
    let name = new.tracks.first()?.name.as_deref();
    let ind = d.kid_indent(&t.kids, "\n    ");
    let mut s = String::from(&text[t.node.start..t.node.open_end]);
    if let Some(n) = name {
        if named(&t.kids, b"name").next().is_none() {
            s.push_str(&ind);
            s.push_str(&tag("name", &esc(n)));
        }
    }
    for (kname, k) in &t.kids {
        match kname.as_slice() {
            b"trkseg" => {}
            b"name" => {
                if let Some(n) = name {
                    s.push_str(indent(text, k.start));
                    s.push_str(&tag("name", &esc(n)));
                }
            }
            _ => s.push_str(&d.with_indent(*k)),
        }
    }
    let seg_ind = named(&t.kids, b"trkseg")
        .next()
        .map(|k| indent(text, k.start).to_owned())
        .unwrap_or_else(|| ind.clone());
    for seg in segs {
        s.push_str(&seg_ind);
        s.push_str("<trkseg>");
        for p in seg {
            s.push_str(&d.with_indent(*p));
        }
        s.push_str(&seg_ind);
        s.push_str("</trkseg>");
    }
    s.push_str(indent(text, t.node.close_start));
    s.push_str(&text[t.node.close_start..t.node.end]);
    Some(s)
}

/// Kök etiketinin ad alanı bildirimleri (`xmlns` ve `xmlns:önek`).
fn namespaces(start_tag: &str) -> Option<Vec<(String, String)>> {
    let mut r = Reader::from_str(start_tag);
    let e = match r.read_event().ok()? {
        Event::Start(e) => e.into_owned(),
        _ => return None,
    };
    let mut out = Vec::new();
    for a in e.attributes() {
        let a = a.ok()?;
        let key = String::from_utf8_lossy(a.key.as_ref()).into_owned();
        if key == "xmlns" || key.starts_with("xmlns:") {
            // Ham değer: karşılaştırılır ve olduğu gibi geri yazılır.
            out.push((key, String::from_utf8_lossy(&a.value).into_owned()));
        }
    }
    Some(out)
}

/// [`crate::ops::merge`] sonucu `new`, özgün dosyalardan (`texts`, birleştirme
/// sırasıyla) kurulmuş olarak: işaret noktaları, rotalar ve izler olduğu gibi
/// taşınır, ad alanı bildirimleri birleşir.
pub fn merge(texts: &[&str], new: &Gpx) -> Option<String> {
    let docs: Vec<Doc> = texts.iter().map(|t| Doc::read(t)).collect::<Option<_>>()?;
    let first = docs.first()?;
    let root_tag = &first.text[first.root.start..first.root.open_end];
    // Ad alanları: aynı önek başka belgede farklı adrese bağlıysa (Garmin
    // TrackPointExtension v1/v2) o belgeden taşınan öğelere kendi bildirimi
    // yazılır. Öneksiz ad alanı yalnızca GPX 1.0/1.1 farkıysa yok sayılır.
    let mut ns = namespaces(root_tag)?;
    let mut extra = String::new();
    let mut own: Vec<Vec<(String, String)>> = vec![Vec::new(); docs.len()];
    for (i, d) in docs.iter().enumerate().skip(1) {
        for (k, v) in namespaces(&d.text[d.root.start..d.root.open_end])? {
            match ns.iter().find(|(a, _)| *a == k) {
                Some((_, w)) if *w != v => {
                    let gpx = |u: &str| u.contains("topografix.com/GPX/1/");
                    if k != "xmlns" {
                        own[i].push((k, v));
                    } else if !(gpx(w) && gpx(&v)) {
                        return None;
                    }
                }
                Some(_) => {}
                None => {
                    extra.push_str(&format!(" {k}=\"{v}\""));
                    ns.push((k, v));
                }
            }
        }
    }
    let ind = first.kid_indent(&first.kids, "\n  ");
    let mut out = String::with_capacity(texts.iter().map(|t| t.len()).sum());
    out.push_str(&first.text[..first.root.start]);
    out.push_str(&root_tag[..root_tag.len() - 1]);
    out.push_str(&extra);
    out.push('>');
    let edits = name_time_edits(new);
    // Kaynakların açıklamaları birleşir (kaydın öbür üst bilgileri dosyaya özgüdür).
    let mut descs: Vec<&str> = Vec::new();
    for d in &docs {
        let meta = match named(&d.kids, b"metadata").next() {
            Some(m) => children(d.text, m)?,
            None => Kids::new(),
        };
        for n in named(&meta, b"desc").chain(named(&d.kids, b"desc")) {
            let t = d.text[n.open_end..n.close_start].trim();
            if !t.is_empty() && !descs.contains(&t) {
                descs.push(t);
            }
        }
    }
    if !edits.is_empty() || !descs.is_empty() {
        let part = |name: &str| {
            edits
                .iter()
                .find(|e| e.0 == name)
                .map_or("", |e| e.1.as_str())
        };
        out.push_str(&ind);
        out.push_str("<metadata>");
        out.push_str(part("name"));
        if !descs.is_empty() {
            out.push_str(&tag("desc", &descs.join("\n")));
        }
        out.push_str(part("time"));
        out.push_str("</metadata>");
    }
    // Taşınan öğenin metni; gerekiyorsa kendi ad alanı bildirimiyle.
    let el = |i: usize, n: Node| -> String {
        let text = docs[i].el(n);
        // Öğe öneki kendisi bildiriyorsa ikinci kez yazılmaz (geçersiz XML olur).
        let tag = &docs[i].text[n.start..n.open_end];
        let add: String = own[i]
            .iter()
            .filter(|(k, _)| namespaces(tag).is_none_or(|t| !t.iter().any(|(a, _)| a == k)))
            .map(|(k, v)| format!(" {k}=\"{v}\""))
            .collect();
        match text[1..].find(|c: char| c.is_whitespace() || c == '>' || c == '/') {
            Some(at) if !add.is_empty() => {
                format!("{}{add}{}", &text[..at + 1], &text[at + 1..])
            }
            _ => text.to_owned(),
        }
    };
    for kind in [&b"wpt"[..], b"rte"] {
        for (i, d) in docs.iter().enumerate() {
            for n in named(&d.kids, kind) {
                out.push_str(&ind);
                out.push_str(&el(i, n));
            }
        }
    }
    for (i, d) in docs.iter().enumerate() {
        // Adsız izler kaydın adını alır (ops::merge gibi).
        let fallback = d
            .old
            .tracks
            .iter()
            .chain(&d.old.routes)
            .find_map(|t| t.name.clone())
            .or_else(|| d.old.name.clone());
        for t in &d.trks {
            out.push_str(&ind);
            match (&fallback, named(&t.kids, b"name").next()) {
                (Some(n), None) => {
                    let whole = el(i, t.node);
                    // Başlangıç etiketinin sonu (sondan sayılır: bildirim eklenmiş olabilir).
                    let head = whole.len() - (t.node.end - t.node.open_end);
                    out.push_str(&whole[..head]);
                    out.push_str(&d.kid_indent(&t.kids, ""));
                    out.push_str(&tag("name", &esc(n)));
                    out.push_str(&whole[head..]);
                }
                _ => out.push_str(&el(i, t.node)),
            }
        }
    }
    // Dosya düzeyindeki uzantılar tek öğede toplanır.
    let mut ext = String::new();
    for (i, d) in docs.iter().enumerate() {
        for x in named(&d.kids, b"extensions") {
            for (_, n) in &children(d.text, x)? {
                ext.push_str(&el(i, *n));
            }
        }
    }
    if !ext.is_empty() {
        out.push_str(&ind);
        out.push_str(&tag("extensions", &ext));
    }
    out.push_str(indent(first.text, first.root.close_start));
    out.push_str(&first.text[first.root.close_start..]);
    verified(out, new)
}
