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
                Some(prev) if prev.mode == leg.mode && leg.start - prev.end <= 10 * 60_000 => {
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
fn merge_weak(mut runs: Vec<Run>, t: &[i64], d: &[f64], rules: &Rules) -> Vec<Run> {
    let last = t.len() - 1;
    loop {
        if runs.len() < 2 {
            return runs;
        }
        let span = |k: usize, runs: &[Run]| {
            let b = runs.get(k + 1).map_or(last, |n| n.a);
            (t[b] - t[runs[k].a], d[b] - d[runs[k].a])
        };
        let weak = |k: usize, runs: &[Run]| {
            let (ms, m) = span(k, runs);
            match runs[k].mode {
                Mode::Foot => ms < 180_000 || m < 150.0,
                _ => ms < 90_000 || m < 400.0 || runs[k].peak < rules.fast_peak,
            }
        };
        let Some(k) = (0..runs.len())
            .filter(|&k| weak(k, &runs))
            .min_by_key(|&k| span(k, &runs).0)
        else {
            return runs;
        };
        // Komşulardan uzun olanın türü.
        let prev = k.checked_sub(1).map(|j| (span(j, &runs).0, runs[j].mode));
        let next = runs
            .get(k + 1)
            .map(|_| (span(k + 1, &runs).0, runs[k + 1].mode));
        let mode = match (prev, next) {
            (Some(p), Some(n)) => {
                if p.0 >= n.0 {
                    p.1
                } else {
                    n.1
                }
            }
            (Some(p), None) => p.1,
            (None, Some(n)) => n.1,
            (None, None) => return runs,
        };
        runs[k].mode = mode;
        // Aynı türden komşular birleşir.
        let mut merged: Vec<Run> = Vec::with_capacity(runs.len());
        for r in runs {
            match merged.last_mut() {
                Some(m) if m.mode == r.mode => m.peak = m.peak.max(r.peak),
                _ => merged.push(r),
            }
        }
        runs = merged;
    }
}
