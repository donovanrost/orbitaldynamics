//! Decision inputs contain no plant state, actuator requests or future samples.
use super::*;
use recording::word;
use shadow::layout::*;
use tag::{Quality, Scenario, Source, TagV1};

struct Math;
impl nav::Sqrt for Math {
    fn sqrt(x: f64) -> f64 {
        x.sqrt()
    }
}
pub struct Observer<'a> {
    epoch: tag::ScenarioEpoch,
    fixes: &'a [Option<nav::Fix>; 6],
    plans: &'a [shadow::Frame; 2],
    orbit: nav::Navigator<Math>,
    work: nav::Scratch,
}
pub struct Assessment {
    pub frame: shadow::Frame,
    pub coverage: u8,
    pub decision: shadow::Decision,
}
pub type Minute = (nav::Report, nav::Estimate, TagV1<Scenario>);
impl<'a> Observer<'a> {
    pub fn new(record: &'a Recording) -> Result<Self, Error> {
        let mut orbit = nav::Navigator::gnss_minute();
        orbit
            .initialize(&record.prior)
            .map_err(|_| Error::InvalidInput("prior"))?;
        let this = Self {
            epoch: record.epoch,
            fixes: &record.fixes,
            plans: &record.plans,
            orbit,
            work: Default::default(),
        };
        if this.tag()?.sample != Scenario(0) {
            return Err(TIME);
        }
        Ok(this)
    }
    fn tag(&self) -> Result<TagV1<Scenario>, Error> {
        self.epoch
            .map(self.orbit.tag())
            .ok_or(Error::InvalidInput("epoch range"))
    }
    pub fn navigate(&mut self, now: u64) -> Result<Option<Minute>, Error> {
        let gps = self
            .epoch
            .0
            .0
            .checked_add_unsigned(now)
            .ok_or(Error::InvalidInput("GPS overflow"))?;
        if !now.is_multiple_of(60 * T) {
            return Ok(None);
        }
        let report = if now == 0 {
            self.orbit.estimate().unwrap().outcome
        } else {
            let fix = self.fixes[(now / (60 * T)) as usize - 1].as_ref();
            if fix.is_some_and(|f| f.tag != gps) {
                return Err(TIME);
            }
            self.orbit.step(gps, fix, &mut self.work)
        };
        Ok(Some((report, *self.orbit.estimate().unwrap(), self.tag()?)))
    }
    pub fn assess(
        &self,
        now: u64,
        m: Message<control::Estimate>,
        active: bool,
    ) -> Result<Assessment, Error> {
        let mut frame = self.plans[usize::from(now == 360 * T)];
        let hi = word(&frame, HI);
        if word(&frame, LO) != now || hi < now {
            return Err(TIME);
        }
        let orbit = self.tag()?;
        let coverage = if orbit.quality != Quality::Valid {
            2
        } else {
            u8::from(!orbit.covers(Scenario(now)) || !orbit.covers(Scenario(hi)))
        };
        let through = SAMPLES + 8 * 32 + 16;
        if coverage == 0 {
            let cap = orbit.valid_through.0.min(word(&frame, through));
            put(&mut frame, through, cap)
        } else if frame[QUALITY + 8] == Quality::Valid as u8 {
            frame[QUALITY + 8] = Quality::Invalid as u8
        }
        frame[LABELS + 8] = Source::ReferenceStandIn as u8;
        let pose = TagV1 {
            sample: Scenario(m.sample),
            valid_through: Scenario(now + 1000),
            quality: if m.valid {
                Quality::Valid
            } else {
                Quality::Invalid
            },
            source: Source::ReferenceStandIn,
        };
        let evidence = if m.sample == now {
            bounds(m.value, hi - now, word(&frame, DURATION))
        } else {
            None
        };
        let [angle, speed, growth] = evidence.unwrap_or_default();
        for (i, value) in [m.sample, m.arrival, pose.valid_through.0, angle]
            .into_iter()
            .enumerate()
        {
            put(&mut frame, SAMPLES + 64 + 8 * i, value);
        }
        put(&mut frame, ANGLE_HIGH, 50);
        put(&mut frame, SPEED, speed);
        put(&mut frame, GROWTH, growth);
        frame[LABELS + 2] = pose.source as u8;
        frame[QUALITY + 2] = if active && pose.covers(Scenario(hi)) && evidence.is_some() {
            Quality::Valid
        } else {
            Quality::Invalid
        } as u8;
        let decision = shadow::decide(&shadow::prepare(&frame));
        Ok(Assessment {
            frame,
            coverage,
            decision,
        })
    }
}
fn put(f: &mut shadow::Frame, i: usize, x: u64) {
    f[i..i + 8].copy_from_slice(&x.to_le_bytes())
}

// Only for the recorded 5I, X/Y/Z/Z identity hold. Round outward before
// projecting through every possible one-second hold, including a fraction.
fn bounds(e: control::Estimate, width: u64, duration: u64) -> Option<[u64; 3]> {
    if !e
        .attitude
        .0
        .into_iter()
        .chain(e.body_rate.0)
        .all(f64::is_finite)
    {
        return None;
    }
    let n = width.checked_add(duration)?.div_ceil(T);
    if !(1..=11).contains(&n) {
        return None;
    }
    let norm = |v: [f64; 3]| {
        v.into_iter()
            .fold(0., |s, x| (s + (x * x).next_up()).next_up())
            .sqrt()
            .next_up()
    };
    let units = |x: f64| (x * 57_295_780.).next_up().ceil() as u64;
    let [w, x, y, z] = e.attitude.0;
    let angle = units((2. * norm([x, y, z]) / w.abs()).next_up()).min(180_000_000);
    let speed = units(norm(e.body_rate.0)).checked_add(10)?;
    let (mut pos, mut vel, mut growth) = (angle + 50, speed, 0);
    for _ in 0..n {
        let damping = vel.checked_add(10)?.checked_mul(26)?.div_ceil(100);
        growth = pos.checked_add(50)?.div_ceil(100) + damping + 1;
        pos = pos.checked_add(vel)?.checked_add(growth.div_ceil(2))?;
        vel = vel.checked_add(growth)?;
    }
    Some([angle, speed, growth])
}
