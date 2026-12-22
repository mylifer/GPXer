//! GPX düzenleme işlemleri: kırpma, bölme, birleştirme.
//!
//! Nokta sıra numaraları, dosyanın asıl segmentleri (iz varsa izler, yoksa
//! rotalar) uç uca eklenmiş gibi sayılır; [`crate::Detail::idx`] ile aynıdır.

use crate::parse::{Gpx, Point, Track, Waypoint};
use crate::{haversine_m, primary_segments};

/// Segmentlerin `[start, end]` (dahil) aralığına düşen kısımları. Segment
/// sınırları korunur.
pub fn slice_segments(segments: &[&[Point]], start: usize, end: usize) -> Vec<Vec<Point>> {
    let mut out = Vec::new();
    let mut offset = 0;
    for seg in segments {
        let (a, b) = (offset, offset + seg.len());
        offset = b;
        let lo = start.max(a);
        let hi = end.saturating_add(1).min(b);
        if lo < hi {
            out.push(seg[lo - a..hi - a].to_vec());
        }
    }
    out
}

/// İşaret noktasının en yakın olduğu asıl noktanın sıra numarası.
fn nearest_index(segments: &[&[Point]], w: &Waypoint) -> Option<usize> {
    segments
        .iter()
        .flat_map(|s| s.iter())
        .enumerate()
        .map(|(i, p)| (i, haversine_m(p, &w.point)))
        .min_by(|a, b| a.1.total_cmp(&b.1))
        .map(|(i, _)| i)
}

fn track_name(gpx: &Gpx) -> Option<String> {
    gpx.tracks
        .iter()
        .chain(&gpx.routes)
        .find_map(|t| t.name.clone())
        .or_else(|| gpx.name.clone())
}

/// Her işaret noktasının en yakın asıl noktası.
fn nearest_indices(gpx: &Gpx) -> Vec<Option<usize>> {
    let segments = primary_segments(gpx);
    gpx.waypoints
        .iter()
        .map(|w| nearest_index(&segments, w))
        .collect()
}

/// `nearest`: [`nearest_indices`] (bölmede iki parça için bir kez hesaplanır).
fn part(
    gpx: &Gpx,
    start: usize,
    end: usize,
    name: Option<String>,
    nearest: &[Option<usize>],
) -> Gpx {
    let segments = primary_segments(gpx);
    let waypoints = gpx
        .waypoints
        .iter()
        .zip(nearest)
        .filter(|(_, n)| n.is_none_or(|i| i >= start && i <= end))
        .map(|(w, _)| w.clone())
        .collect();
    let parts = slice_segments(&segments, start, end);
    let time = parts.iter().flatten().find_map(|p| p.time);
    Gpx {
        name: name.clone(),
        time,
        tracks: vec![Track {
            name,
            segments: parts,
        }],
        // İzli dosyada rotalar (planlanan güzergâh) kırpılmaz, olduğu gibi kalır.
        routes: if gpx.tracks.is_empty() {
            Vec::new()
        } else {
            gpx.routes.clone()
        },
        waypoints,
    }
}

fn point_count(gpx: &Gpx) -> usize {
    primary_segments(gpx).iter().map(|s| s.len()).sum()
}

/// `[start, end]` aralığını yeni bir kayıt olarak döndürür.
pub fn trim(gpx: &Gpx, start: usize, end: usize) -> Option<Gpx> {
    let n = point_count(gpx);
    if n == 0 || start > end || start >= n {
        return None;
    }
    let base = track_name(gpx).unwrap_or_else(|| "İz".into());
    Some(part(
        gpx,
        start,
        end.min(n - 1),
        Some(format!("{base} (kırpılmış)")),
        &nearest_indices(gpx),
    ))
}

/// `at` noktasından ikiye böler; nokta iki parçada da bulunur ki aralarında
/// boşluk kalmasın.
pub fn split(gpx: &Gpx, at: usize) -> Option<(Gpx, Gpx)> {
    let n = point_count(gpx);
    if n < 3 || at == 0 || at >= n - 1 {
        return None;
    }
    let base = track_name(gpx).unwrap_or_else(|| "İz".into());
    let nearest = nearest_indices(gpx);
    Some((
        part(gpx, 0, at, Some(format!("{base} (1. kısım)")), &nearest),
        part(gpx, at, n - 1, Some(format!("{base} (2. kısım)")), &nearest),
    ))
}

fn merge_start(g: &Gpx) -> Option<i64> {
    let times = || {
        g.tracks
            .iter()
            .chain(&g.routes)
            .flat_map(|t| t.segments.iter())
            .flatten()
            .filter_map(|p| p.time)
    };
    // Uydu kilidinden önceki 1970 gibi saçma zamanlar başlangıç değildir;
    // başka zaman yoksa sıra yine de onlarla belirlenir.
    times()
        .find(|t| (crate::PLAUSIBLE_FROM_MS..crate::PLAUSIBLE_TO_MS).contains(t))
        .or(g.time)
        .or_else(|| times().next())
}

/// [`merge`]'ün kayıtları birleştirdiği sıra (başlangıç zamanına göre;
/// zamansızlar sonda).
pub fn merge_order(parts: &[Gpx]) -> Vec<usize> {
    let mut order: Vec<usize> = (0..parts.len()).collect();
    order.sort_by_key(|&i| merge_start(&parts[i]).unwrap_or(i64::MAX));
    order
}

/// Kayıtları başlangıç zamanına göre sıralayıp tek dosyada birleştirir; her
/// kaydın her izi ayrı bir iz (trk) olarak, adıyla korunur (adsız izler
/// kaydın adını alır). İzli kayıtların rotaları da taşınır.
pub fn merge(parts: Vec<Gpx>, name: Option<String>) -> Gpx {
    let order = merge_order(&parts);
    let mut slots: Vec<Option<Gpx>> = parts.into_iter().map(Some).collect();
    let parts: Vec<Gpx> = order.iter().filter_map(|&i| slots[i].take()).collect();
    let time = parts.iter().filter_map(merge_start).min();
    let mut out = Gpx {
        name,
        time,
        ..Gpx::default()
    };
    for mut g in parts {
        let tname = track_name(&g);
        // Segmentler kopyalanmadan taşınır (büyük kayıtlarda bellek iki
        // katına çıkmasın).
        let source = if g.tracks.is_empty() {
            std::mem::take(&mut g.routes)
        } else {
            out.routes.append(&mut g.routes);
            std::mem::take(&mut g.tracks)
        };
        for t in source
            .into_iter()
            .filter(|t| t.segments.iter().any(|s| !s.is_empty()))
        {
            out.tracks.push(Track {
                name: t.name.or_else(|| tname.clone()),
                segments: t.segments,
            });
        }
        out.waypoints.extend(g.waypoints);
    }
    out
}

/// Asıl segmentler (izler, yoksa rotalar), değiştirilebilir.
fn primary_segments_mut(gpx: &mut Gpx) -> impl Iterator<Item = &mut Vec<Point>> {
    let source = if gpx.tracks.is_empty() {
        &mut gpx.routes
    } else {
        &mut gpx.tracks
    };
    source.iter_mut().flat_map(|t| t.segments.iter_mut())
}

/// `[start, end]` (dahil) noktalarını siler; komşular düz çizgiyle birleşir.
/// Boşalan segmentler atılır. Silinen nokta sayısını döner.
pub fn delete_range(gpx: &mut Gpx, start: usize, end: usize) -> usize {
    let mut k = 0;
    let mut removed = 0;
    for seg in primary_segments_mut(gpx) {
        seg.retain(|_| {
            let keep = k < start || k > end;
            k += 1;
            if !keep {
                removed += 1;
            }
            keep
        });
    }
    for t in gpx.tracks.iter_mut().chain(gpx.routes.iter_mut()) {
        t.segments.retain(|s| !s.is_empty());
    }
    removed
}

/// `index` sıralı noktayı yeni konuma taşır.
pub fn move_point(gpx: &mut Gpx, index: usize, lat: f64, lon: f64) -> bool {
    let mut k = 0;
    for seg in primary_segments_mut(gpx) {
        if index < k + seg.len() {
            let p = &mut seg[index - k];
            p.lat = lat;
            p.lon = lon;
            return true;
        }
        k += seg.len();
    }
    false
}

/// Gizlilik bölgeleri: `(enlem, boylam, yarıçap m)` çemberlerinin içindeki
/// noktaları ve işaret noktalarını siler; segmentler bölgede bölünür (çizgi
/// bölgeden geçmesin). Silinen nokta sayısını döner.
pub fn mask_zones(gpx: &mut Gpx, zones: &[(f64, f64, f64)]) -> usize {
    if zones.is_empty() {
        return 0;
    }
    let inside = |lat: f64, lon: f64| {
        zones.iter().any(|&(zl, zo, r)| {
            let p = Point {
                lat,
                lon,
                ..Default::default()
            };
            let z = Point {
                lat: zl,
                lon: zo,
                ..Default::default()
            };
            crate::stats::haversine_m(&p, &z) <= r
        })
    };
    let mut removed = 0;
    for t in gpx.tracks.iter_mut().chain(gpx.routes.iter_mut()) {
        let mut out: Vec<Vec<Point>> = Vec::new();
        for seg in std::mem::take(&mut t.segments) {
            let mut cur: Vec<Point> = Vec::new();
            for p in seg {
                if inside(p.lat, p.lon) {
                    removed += 1;
                    if !cur.is_empty() {
                        out.push(std::mem::take(&mut cur));
                    }
                } else {
                    cur.push(p);
                }
            }
            if !cur.is_empty() {
                out.push(cur);
            }
        }
        t.segments = out;
    }
    gpx.tracks.retain(|t| !t.segments.is_empty());
    gpx.routes.retain(|t| !t.segments.is_empty());
    let before = gpx.waypoints.len();
    gpx.waypoints.retain(|w| !inside(w.point.lat, w.point.lon));
    removed + before - gpx.waypoints.len()
}
