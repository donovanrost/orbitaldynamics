//! Angular clearance on uniform UTC ticks, using ordered inertial anchors.
//! A borderline result requests scalar review. Checks may skip already
//! evaluated ticks, while diagnostics always visit every tick.
use orbital_trajectory::{OrbitSample, Reconstruction, V};
use std::f64::consts::PI;
pub const MAX_TICKS: usize = 512;
const KM_BAND: f64 = 1e-8;
const DEG_BAND: f64 = 1e-10;

fn dot(a: V, b: V) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
fn norm(a: V) -> f64 {
    dot(a, a).sqrt()
}

#[inline(always)]
fn angle(a: V, b: V) -> f64 {
    let cross = [
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    ];
    norm(cross).atan2(dot(a, b)) * 180.0 / PI
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Status {
    Supported,
    Violated,
    Replay,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Rule {
    Absent,
    Proved,
    Unknown,
}
#[derive(Clone, Copy, Debug)]
pub struct Diagnostic {
    pub status: Status,
    pub position_km: V,
    pub lower_margin_deg: f64,
    pub upper_margin_deg: f64,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Outcome {
    pub index: usize,
    pub status: Status,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Error {
    Count,
    Skip,
    Anchors,
    Time,
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Count => f.write_str("invalid limb count"),
            Self::Skip => f.write_str("invalid limb skip"),
            Self::Anchors => f.write_str("invalid limb anchors"),
            Self::Time => f.write_str("invalid limb time"),
        }
    }
}

impl core::error::Error for Error {}

#[derive(Clone, Copy, Debug)]
pub struct Skip {
    pub offset: usize,
    pub stride: usize,
}
#[derive(Clone, Copy)]
pub struct Hold {
    pub start_s: f64,
    pub step_s: f64,
    pub count: usize,
    pub model: Reconstruction,
    pub radius_km: f64,
    pub axis: V,
    pub low_deg: f64,
    pub high_deg: f64,
    pub rule: Rule,
}
impl Hold {
    /// Index equals count on success. Anchor order is supplied by the caller.
    pub fn check(
        &self,
        anchors: impl ExactSizeIterator<Item = OrbitSample>,
        skip: Option<Skip>,
    ) -> Result<Outcome, Error> {
        self.scan(anchors, skip, true, |_| {})
    }
    pub fn diagnostics(
        &self,
        anchors: impl ExactSizeIterator<Item = OrbitSample>,
        emit: impl FnMut(Diagnostic),
    ) -> Result<Outcome, Error> {
        self.scan(anchors, None, false, emit)
    }
    #[inline(always)]
    fn scan(
        &self,
        anchors: impl ExactSizeIterator<Item = OrbitSample>,
        skip: Option<Skip>,
        early: bool,
        mut emit: impl FnMut(Diagnostic),
    ) -> Result<Outcome, Error> {
        let Self {
            start_s: start,
            step_s: step,
            count,
            model,
            radius_km: radius,
            axis,
            low_deg: low,
            high_deg: high,
            rule,
        } = *self;
        if !(1..=MAX_TICKS).contains(&count) {
            return Err(Error::Count);
        }
        if skip.is_some_and(|s| !(2..=20).contains(&s.stride) || s.offset >= s.stride) {
            return Err(Error::Skip);
        }
        if !(1..=MAX_TICKS + 2).contains(&anchors.len()) {
            return Err(Error::Anchors);
        }
        if !start.is_finite() || !(step > 0. && step.is_finite()) {
            return Err(Error::Time);
        }
        let mut source = anchors.peekable();
        let mut current = source.next().ok_or(Error::Anchors)?;
        let mut first = Outcome {
            index: count,
            status: Status::Supported,
        };
        let Skip { offset, stride } = skip.unwrap_or(Skip {
            offset: count,
            stride: 0,
        });
        let mut next_skip = offset;
        for i in 0..count {
            if i == next_skip {
                next_skip += stride;
                continue;
            }
            let t = start + (i as f64) * step;

            while let Some(next) = source.next_if(|a| a.utc_s <= t) {
                current = next
            }
            let h = t - current.utc_s;
            let r = model
                .position(current, t, || source.peek().copied())
                // A rounded slice may miss a cubic bracket. A zero radius
                // requests scalar review and leaves zero diagnostic coordinates.
                .unwrap_or([0.0; 3]);
            let d = norm(r);
            let (code, lo, hi) = if h < 0.0 || !d.is_finite() || d <= radius + KM_BAND {
                (Status::Replay, 0.0, 0.0)
            } else {
                let nadir = r.map(|x| -x * (1.0 / d));
                let clearance = angle(axis, nadir) - (radius / d).asin() * 180.0 / PI;
                let (lo, hi) = (clearance - low, high - clearance);
                let code = if !lo.is_finite()
                    || !hi.is_finite()
                    || lo.abs() <= DEG_BAND
                    || hi.abs() <= DEG_BAND
                {
                    Status::Replay
                } else if lo < 0.0 || hi < 0.0 {
                    Status::Violated
                } else {
                    Status::Supported
                };
                (code, lo, hi)
            };

            if first.index == count && (code != Status::Supported || rule == Rule::Unknown) {
                first = Outcome {
                    index: i,
                    status: if rule == Rule::Unknown {
                        Status::Replay
                    } else {
                        code
                    },
                };
                if early {
                    return Ok(first);
                }
            }
            emit(Diagnostic {
                status: code,
                position_km: r,
                lower_margin_deg: lo,
                upper_margin_deg: hi,
            });
        }
        Ok(first)
    }
}

#[test]
fn unknown_rule_preserves_limbs_and_skips_only_checks() {
    let anchors = [
        OrbitSample::from([0., 7000., 0., 0., 0., 7., 0.]),
        OrbitSample::from([1., 7000., 7., 0., 0., 7., 0.]),
    ];
    let h = Hold {
        start_s: 0.,
        step_s: 1.,
        count: 3,
        model: Reconstruction::cubic(),
        radius_km: 6378.,
        axis: [0., 0., 1.],
        low_deg: 0.,
        high_deg: 90.,
        rule: Rule::Unknown,
    };
    assert_eq!(
        h.check(
            anchors.into_iter(),
            Some(Skip {
                offset: 0,
                stride: 2
            })
        )
        .unwrap(),
        Outcome {
            index: 1,
            status: Status::Replay
        }
    );
    let mut rows = vec![];
    assert_eq!(
        h.diagnostics(anchors.into_iter(), |d| rows.push(d))
            .unwrap()
            .index,
        0
    );
    assert_eq!(rows[0].status, Status::Supported);
    assert_eq!(rows[2].status, Status::Replay);
    assert_eq!(rows[2].position_km, [0.; 3]);
    assert_eq!(
        Hold {
            rule: Rule::Absent,
            ..h
        }
        .check(anchors.into_iter(), None)
        .unwrap()
        .index,
        2
    );
}
