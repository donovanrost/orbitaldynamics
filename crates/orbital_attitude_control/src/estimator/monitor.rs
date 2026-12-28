//! Measurement-only checks for the one-second, principal-axis host study.
use super::*;

pub const LIMIT: f64 = 40.13;

#[derive(Clone, Copy, Default)]
pub struct Pair {
    pub mid: Option<Message<Vector>>,
    pub end: Option<Message<Vector>>,
}

#[derive(Default)]
pub struct Evidence {
    pub sum: f64,
    pub count: usize,
    pub alarm: bool,
}
impl Evidence {
    fn test(&mut self, squared: f64) {
        self.sum += squared;
        self.count += 1;
        self.alarm |= squared > LIMIT;
    }
}

#[derive(Default)]
struct History {
    last: Option<u64>,

    pairs: usize,
    mean: Vector,
}
#[derive(Default)]
pub struct PairMonitor {
    history: History,
    waiting: bool,
}
impl PairMonitor {
    pub fn reset(&mut self) {
        self.waiting = false;
        self.history = History::default();
    }

    fn observe(&mut self, p: &Packet, second: &Pair, cfg: Config) -> Option<Evidence> {
        let now = p.now;
        let h = &mut self.history;
        if !now.is_multiple_of(T) {
            return None;
        }
        if h.last.is_some_and(|t| now.checked_sub(t) != Some(T)) {
            *h = History::default();
        }
        if p.end?.sample != second.end?.sample || (now > 0 && p.mid?.sample != second.mid?.sample) {
            return None;
        }
        let end = reading(p.end, now, 0, cfg.latency)?;
        let mid = if now > 0 {
            Some(reading(p.mid, now, T / 2, cfg.latency)?)
        } else {
            None
        };
        let mut result = Evidence::default();
        let other = reading(second.end, now, 0, cfg.latency)?;
        if let Some(mid) = mid {
            h.compare(
                mid,
                reading(second.mid, now, T / 2, cfg.latency)?,
                &mut result,
                !self.waiting,
                cfg.rate,
            );
        }
        h.compare(end, other, &mut result, !self.waiting, cfg.rate);
        h.last = Some(now);
        Some(result)
    }

    pub fn tick<S: Sqrt>(
        &mut self,
        f: &mut Filter<S>,
        p: Packet,
        second: Pair,
    ) -> (Output, Evidence) {
        let mut evidence = Evidence::default();
        if !self.waiting {
            if let Some(e) = self.observe(&p, &second, f.cfg) {
                evidence = e;
            } else {
                self.history = History::default();
            }
            if evidence.alarm {
                self.history = History::default();
                self.waiting = true;
                f.gyro_fault(p.now);
            }
        }
        if !self.waiting {
            return (f.tick(p), evidence);
        }
        // The alarm cleared the snapshot ring. Its depth now excludes
        // pre-alarm fixes while allowing replay from the alarm tick.
        let mut out = f.tick(p);
        if out.event == Event::Accepted {
            self.observe(&p, &second, f.cfg);
            self.waiting = false;
        }
        if evidence.alarm {
            out.event = Event::GyroFault;
            debug_assert!(!out.message.valid);
        }
        (out, evidence)
    }
}

impl History {
    #[inline]
    fn compare(
        &mut self,
        primary: Vector,
        other: Vector,
        result: &mut Evidence,
        test: bool,
        rate: f64,
    ) {
        let innovation: Vector = from_fn(|i| primary[i] - other[i] - self.mean[i]);
        self.pairs += 1;
        let gain = 1. / self.pairs as f64;
        if test && self.pairs > 1 {
            let squared = innovation.iter().map(|x| x * x).sum::<f64>();
            result.test(squared * (1. - gain) / (2. * rate * rate));
        }
        self.mean = from_fn(|i| self.mean[i] + gain * innovation[i]);
    }
}
