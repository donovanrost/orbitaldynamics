use super::{era, Table};
/// Epoch scale of J2000 seconds. TDB uses the geocentric Circular 179 approximation.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Scale {
    Utc,
    Tai,
    Tt,
    Tdb,
}
impl TryFrom<u8> for Scale {
    type Error = ();
    fn try_from(x: u8) -> Result<Self, ()> {
        match x {
            0 => Ok(Self::Utc),
            1 => Ok(Self::Tai),
            2 => Ok(Self::Tt),
            _ => Err(()),
        }
    }
}
const UNIT: i64 = 1_000_000_000_000_000;
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Instant {
    pub sec: i64,
    pub fs: i64,
}
impl Instant {
    fn add(self, seconds: i64, fraction: i64) -> Self {
        let fs = self.fs + fraction;
        Self {
            sec: self.sec + seconds + fs.div_euclid(UNIT),
            fs: fs.rem_euclid(UNIT),
        }
    }
    pub fn project(self) -> f64 {
        if self.sec < 0 && self.fs > 0 {
            (self.sec + 1) as f64 + (self.fs - UNIT) as f64 / UNIT as f64
        } else {
            self.sec as f64 + self.fs as f64 / UNIT as f64
        }
    }
}

fn integer(bytes: &[u8]) -> i64 {
    i64::from_ne_bytes(bytes[..8].try_into().unwrap())
}

// Rows in reverse date order, supplied by the selected leap publication.
// Historical UTC and unrepresentable civil instants use the scalar resolver.
fn offset(entries: &[u8], sec: i64, utc: bool) -> Option<i64> {
    let mut next = None;
    for r in entries.chunks_exact(24) {
        let start = integer(&r[if utc { 0 } else { 8 }..]);
        let d = integer(&r[16..]);
        if d.unsigned_abs() > 86400 {
            return None;
        }
        if sec >= start {
            if let Some((limit, after)) = next {
                if sec == limit - 1 && (if utc { d > after } else { d < after }) {
                    return None;
                }
            }
            return Some(d);
        }
        next = Some((start, d));
    }
    None
}

// Same one-step inverse as Foundation.TimeScale.
fn tdb_minus_tt(s: f64) -> f64 {
    let t = s / 3_155_760_000.;
    0.001657 * (628.3076 * t + 6.2401).sin()
        + 0.000022 * (575.3385 * t + 4.2970).sin()
        + 0.000014 * (1256.6152 * t + 6.1969).sin()
        + 0.000005 * (606.9777 * t + 4.0212).sin()
        + 0.000005 * (52.9691 * t + 0.4444).sin()
        + 0.000002 * (21.3299 * t + 5.5431).sin()
        + 0.000010 * t * (628.3076 * t + 4.2490).sin()
}
impl Table<'_> {
    /// Resolve TT seconds, ERA radians and EOP from the caller's packed leap
    /// rows (UTC, TAI, offset triples of native i64). The caller must supply
    /// strictly descending UTC and TAI starts for the linear leap scan.
    pub fn resolve(
        &self,
        epoch: Instant,
        scale: Scale,
        fixed: Option<[f64; 5]>,
        leaps: &[u8],
        reject: bool,
    ) -> Option<(f64, f64, [f64; 5])> {
        if leaps.len() % 24 != 0 || leaps.len() > 24000 {
            return None;
        }
        if !(0..UNIT).contains(&epoch.fs) || epoch.sec.unsigned_abs() > 1 << 52 {
            return None;
        }
        let utc = scale == Scale::Utc;
        let tai = match scale {
            Scale::Utc => {
                let d = offset(leaps, epoch.sec, true)?;
                epoch.add(d, 0)
            }
            Scale::Tai => epoch,
            Scale::Tt => epoch.add(-32, -184_000_000_000_000),
            Scale::Tdb => epoch.add(
                -32,
                -184_000_000_000_000 - (tdb_minus_tt(epoch.project()) * UNIT as f64).round() as i64,
            ),
        };
        let tt = tai.add(32, 184_000_000_000_000).project();
        let (d, p) = if let Some(p) = fixed {
            let d = if utc {
                0
            } else {
                offset(leaps, tai.sec, false)?
            };
            (d, p)
        } else {
            self.daily(tai.sec, tai.fs, tai.project(), reject)?
        };
        if d.unsigned_abs() > 86400 || !p[0].is_finite() || p[0].abs() >= 0.9 {
            return None;
        }
        let angle = if utc {
            era(epoch.project(), p[0])
        } else {
            let ut1 = tai.add(-d, (p[0] * UNIT as f64).round() as i64);
            era(ut1.project(), 0.)
        };
        Some((tt, angle, p))
    }
}
