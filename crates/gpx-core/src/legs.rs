//! Kayıt içinde ulaşım türü bölümleri (yaya, bisiklet, araç).
//!
//! Gün boyu tutulan kayıtta (ya da konum geçmişinde) evden yürüyüp otobüse
//! binmek, sonra yine yürümek tek kayıttır; kaydın tek etkinlik türü bunu
//! anlatmaz. Her noktada bir dakikalık pencereyle hız ölçülür, yavaş ve hızlı
//! noktalar bölümlere toplanır, kısa ve zayıf bölümler (trafik ışığı, kısa
//! hızlanma) komşusuna katılır. Tren ile otomobil, bisiklet ile yavaş araç
//! hızdan ayırt edilemez: bisiklet yalnızca kaydın türü bisikletse kullanılır.

use crate::analysis::Activity;
use crate::parse::Point;
use crate::stats::haversine_m;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Mode {
    Foot,
    Bike,
    Vehicle,
    // Hızdan ayırt edilmez; telefonda ya da burada elle seçilir.
    Run,
    Train,
    Ferry,
    Flight,
}

/// Bir ulaşım bölümü: zaman aralığı (Unix ms) ve mesafe.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Leg {
    pub start: i64,
    pub end: i64,
    pub mode: Mode,
    pub distance_m: f64,
}

/// Hız penceresinin yarısı.
const HALF_WINDOW_MS: i64 = 30_000;
/// Bundan yavaş nokta duruyor sayılır (türü komşusundan alır).
const STILL_MS: f64 = 0.5;

struct Rules {
    /// Bundan hızlı nokta yaya değildir.
    foot_max: f64,
    fast: Mode,
    /// Hızlı bölümün en az ulaşması gereken hız.
    fast_peak: f64,
}

impl Rules {
    fn of(activity: Activity) -> Rules {
        match activity {
            Activity::Bike => Rules {
                foot_max: 2.5,
                fast: Mode::Bike,
                fast_peak: 4.0,
            },
            // Koşu 3-5 m/s'dir: araç sayılmasın.
            Activity::Run => Rules {
                foot_max: 6.0,
                fast: Mode::Vehicle,
                fast_peak: 9.0,
            },
            _ => Rules {
                foot_max: 2.5,
                fast: Mode::Vehicle,
                fast_peak: 5.5,
            },
        }
    }
}

struct Run {
    /// İlk noktanın sırası; bölüm bir sonrakinin ilk noktasına dek sürer.
    a: usize,
    mode: Mode,
    peak: f64,
}

/// Boşluklarda bölünmüş parçalardan ulaşım bölümleri, zaman sırasıyla.
/// Zamanı olmayan kayıtta boş döner.
pub fn detect_legs(pieces: &[&[Point]], activity: Activity) -> Vec<Leg> {
    let rules = Rules::of(activity);
    let mut out: Vec<Leg> = Vec::new();
    for piece in pieces {
        let pts: Vec<&Point> = piece.iter().filter(|p| p.time.is_some()).collect();
        if pts.len() < 2 {
            continue;
        }
        let t: Vec<i64> = pts.iter().map(|p| p.time.unwrap_or(0)).collect();
        let mut d = vec![0.0; pts.len()];
        for i in 1..pts.len() {
            d[i] = d[i - 1] + haversine_m(pts[i - 1], pts[i]);
        }
        let speed = window_speeds(&pts, &t);
        let runs = merge_weak(label_runs(&speed, &rules), &t, &d, &rules);
        for (k, r) in runs.iter().enumerate() {
            let b = runs.get(k + 1).map_or(pts.len() - 1, |n| n.a);
            if t[b] <= t[r.a] {
                continue;
            }
            let leg = Leg {
                start: t[r.a],
                end: t[b],
                mode: r.mode,
                distance_m: ((d[b] - d[r.a]) * 10.0).round() / 10.0,
            };
            // Parçalar arası kısa boşlukta aynı tür sürüyorsa tek bölüm.
            match out.last_mut() {
                // Zaman sırası bozuk parçalar (dosyada geriye giden) birleşmez.
                Some(prev)
                    if prev.mode == leg.mode
                        && leg.start >= prev.end
                        && leg.start - prev.end <= 10 * 60_000 =>
                {
                    prev.end = leg.end;
                    prev.distance_m = ((prev.distance_m + leg.distance_m) * 10.0).round() / 10.0;
                }
                _ => out.push(leg),
            }
        }
    }
    out
}

/// Her noktada ±30 sn pencerenin uçları arasındaki düz mesafe / süre (m/s):
/// yerinde dururken GPS'in titremesi yol gibi birikmez. Seyrek kayıtta
/// pencere en az bir komşuyu içerecek kadar genişler.
fn window_speeds(pts: &[&Point], t: &[i64]) -> Vec<f64> {
    let n = t.len();
    let (mut lo, mut hi) = (0usize, 0usize);
    (0..n)
        .map(|i| {
            while t[i] - t[lo] > HALF_WINDOW_MS {
                lo += 1;
            }
            hi = hi.max(i);
            while hi + 1 < n && t[hi + 1] - t[i] <= HALF_WINDOW_MS {
                hi += 1;
            }
            let (a, b) = (lo.min(i.saturating_sub(1)), hi.max((i + 1).min(n - 1)));
            let dt = (t[b] - t[a]) as f64 / 1000.0;
            if dt <= 0.0 {
                0.0
            } else {
                haversine_m(pts[a], pts[b]) / dt
            }
        })
        .collect()
}

/// Hızdan ham bölümler; duran noktalar önceki (baştaysa sonraki) bölüme
/// katılır.
fn label_runs(speed: &[f64], rules: &Rules) -> Vec<Run> {
    let label = |v: f64| {
        if v < STILL_MS {
            None
        } else if v < rules.foot_max {
            Some(Mode::Foot)
        } else {
            Some(rules.fast)
        }
    };
    let Some(first) = speed.iter().find_map(|&v| label(v)) else {
        // Hiç hareket yok: tek yaya bölümü (durulan yer).
        return vec![Run {
            a: 0,
            mode: Mode::Foot,
            peak: 0.0,
        }];
    };
    let mut runs = vec![Run {
        a: 0,
        mode: first,
        peak: 0.0,
    }];
    for (i, &v) in speed.iter().enumerate() {
        if let Some(m) = label(v) {
            if m != runs.last().map_or(m, |r| r.mode) {
                runs.push(Run {
                    a: i,
                    mode: m,
                    peak: 0.0,
                });
            }
        }
        if let Some(r) = runs.last_mut() {
            r.peak = r.peak.max(v);
        }
    }
    runs
}

/// Zayıf bölümleri (en kısası önce) komşusunun türüne çevirip birleştirir.
/// Bağlı liste ve öncelik kuyruğuyla: her birleştirmede yalnızca değişen
/// bölümler yeniden değerlendirilir (O(R log R)).
fn merge_weak(runs: Vec<Run>, t: &[i64], d: &[f64], rules: &Rules) -> Vec<Run> {
    use std::cmp::Reverse;
    use std::collections::BinaryHeap;
    let n = runs.len();
    if n < 2 {
        return runs;
    }
    let last = t.len() - 1;
    let mut runs = runs;
    let mut prev: Vec<Option<usize>> = (0..n).map(|k| k.checked_sub(1)).collect();
    let mut next: Vec<Option<usize>> = (0..n).map(|k| (k + 1 < n).then_some(k + 1)).collect();
    let mut alive = vec![true; n];
    let mut ver = vec![0u32; n];
    let mut count = n;
    let span = |k: usize, runs: &[Run], next: &[Option<usize>]| {
        let b = next[k].map_or(last, |j| runs[j].a);
        (t[b] - t[runs[k].a], d[b] - d[runs[k].a])
    };
    let weak = |k: usize, runs: &[Run], next: &[Option<usize>]| {
        let (ms, m) = span(k, runs, next);
        match runs[k].mode {
            Mode::Foot => ms < 180_000 || m < 150.0,
            _ => ms < 90_000 || m < 400.0 || runs[k].peak < rules.fast_peak,
        }
    };
    // (süre, başlangıç): en kısa, eşitlikte en önceki.
    let mut heap = BinaryHeap::new();
    for k in 0..n {
        if weak(k, &runs, &next) {
            heap.push(Reverse((span(k, &runs, &next).0, runs[k].a, ver[k], k)));
        }
    }
    while let Some(Reverse((_, _, v, k))) = heap.pop() {
        if count < 2 {
            break;
        }
        if !alive[k] || ver[k] != v {
            continue;
        }
        // Komşulardan uzun olanın türü.
        let p = prev[k].map(|j| (span(j, &runs, &next).0, runs[j].mode));
        let q = next[k].map(|j| (span(j, &runs, &next).0, runs[j].mode));
        let mode = match (p, q) {
            (Some(p), Some(q)) => {
                if p.0 >= q.0 {
                    p.1
                } else {
                    q.1
                }
            }
            (Some(p), None) => p.1,
            (None, Some(q)) => q.1,
            (None, None) => break,
        };
        runs[k].mode = mode;
        // Aynı türden komşular birleşir (soldaki kalır).
        let mut cur = k;
        if let Some(j) = prev[cur].filter(|&j| runs[j].mode == mode) {
            runs[j].peak = runs[j].peak.max(runs[cur].peak);
            next[j] = next[cur];
            if let Some(x) = next[cur] {
                prev[x] = Some(j);
            }
            alive[cur] = false;
            count -= 1;
            cur = j;
        }
        if let Some(j) = next[cur].filter(|&j| runs[j].mode == mode) {
            runs[cur].peak = runs[cur].peak.max(runs[j].peak);
            next[cur] = next[j];
            if let Some(x) = next[j] {
                prev[x] = Some(cur);
            }
            alive[j] = false;
            count -= 1;
        }
        for x in [Some(cur), prev[cur], next[cur]].into_iter().flatten() {
            ver[x] += 1;
            if weak(x, &runs, &next) {
                heap.push(Reverse((span(x, &runs, &next).0, runs[x].a, ver[x], x)));
            }
        }
    }
    runs.into_iter()
        .zip(alive)
        .filter_map(|(r, a)| a.then_some(r))
        .collect()
}
