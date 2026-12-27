use crate::Mode;
use rustler::NifMap;

#[derive(Default, NifMap)]
pub struct Window {
    pub segments: Vec<(f64, f64, f64)>,
    pub domain_limit_samples: usize,
    pub near_field_samples: usize,
    pub vacuum_samples: usize,
    pub core_samples: usize,
    pub mixed_samples: usize,
    pub halo_samples: usize,
    pub weak_limit_samples: usize,
    pub saturated_samples: usize,
    pub expected_s: f64,
    pub expected_bits: f64,
    pub minimum: Option<(f64, f64)>,
    pub maximum: Option<(f64, f64)>,
}

#[derive(Default, Clone, Copy)]
pub struct Level {
    pub margin: f64,
    pub outage: f64,
}
pub struct Row {
    pub time: f64,
    pub levels: Vec<Level>,
}
impl Window {
    pub fn integrate(
        &mut self,
        left: &Row,
        right: &Row,
        (start, end): (f64, f64),
        modes: &[Mode],
        deterministic: bool,
        probability: f64,
    ) {
        let dt = right.time - left.time;
        let lo = (start - left.time) / dt;
        let hi = (end - left.time) / dt;
        let interpolate = |a: f64, b: f64, x: f64| a + (b - a) * x;
        let margin =
            |i: usize, x: f64| interpolate(left.levels[i].margin, right.levels[i].margin, x);
        let time = |x: f64| {
            if x == lo {
                start
            } else if x == hi {
                end
            } else {
                left.time + x * dt
            }
        };
        // The maximum of affine margins is convex. Its minimum can also
        // occur at a mode intersection strictly inside this clipped cell.
        let mut observe = |x: f64| {
            let best = (0..modes.len())
                .map(|i| margin(i, x))
                .fold(f64::NEG_INFINITY, f64::max);
            if self.minimum.is_none_or(|v| best < v.0) {
                self.minimum = Some((best, time(x)))
            }
            if self.maximum.is_none_or(|v| best > v.0) {
                self.maximum = Some((best, time(x)))
            }
        };
        observe(lo);
        observe(hi);
        let mut cuts = [0.; 18];
        cuts[0] = lo;
        cuts[1] = hi;
        let mut n = 2;
        for i in 0..modes.len() {
            let a = left.levels[i].margin;
            let b = right.levels[i].margin;
            if (a >= 0.) != (b >= 0.) {
                let x = a / (a - b);
                if lo < x && x < hi {
                    cuts[n] = x;
                    n += 1
                }
            }
            for j in 0..i {
                let u = a - left.levels[j].margin;
                let v = b - right.levels[j].margin;
                if u * v < 0. {
                    let x = u / (u - v);
                    if lo < x && x < hi {
                        observe(x)
                    }
                }
            }
        }
        cuts[..n].sort_unstable_by(f64::total_cmp);
        for pair in cuts[..n].windows(2) {
            let (a, b) = (pair[0], pair[1]);
            let (s, e) = (time(a), time(b));
            if s >= e {
                continue;
            }
            let mid = (a + b) / 2.;
            let Some(i) = (0..modes.len()).rev().find(|&i| margin(i, mid) >= 0.) else {
                continue;
            };
            let rate = modes[i].rate;
            let success = probability
                * if deterministic {
                    1.
                } else {
                    1. - interpolate(left.levels[i].outage, right.levels[i].outage, mid)
                };
            self.expected_s += success * (e - s);
            self.expected_bits += success * (e - s) * rate;
            if let Some(last) = self.segments.last_mut() {
                if last.1 == s && last.2 == rate {
                    last.1 = e;
                    continue;
                }
            }
            self.segments.push((s, e, rate));
        }
    }
}
