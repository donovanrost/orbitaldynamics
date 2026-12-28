//! Sensor-only replay for the experimental grant. No simulator state.
use super::*;
use control::estimator::{
    self as mekf,
    monitor::{Pair, PairMonitor},
};

/// Nominal allocation in estimator_observation.md, rounded up to µdeg.
pub const ALLOWANCE: u64 = 13077;
const RESIDUAL: f64 = 1052.;
pub const WHITE: f64 = 0.0397 / 60.;
pub const WALK: f64 = 0.3 / 60. / 3600.;
/// Two original tape selectors followed by the matched study profiles.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
#[repr(u8)]
pub enum Design {
    #[default]
    Original,
    Isotropic,
    Tracker,
    LowNoise,
}

#[derive(Clone, Copy, Debug, Default)]
pub struct Trial {
    pub design: Design,
    pub damping: bool,
    pub reset: bool,
}

impl Trial {
    pub fn selector(self) -> u8 {
        self.design as u8 | (self.damping as u8) << 2 | (self.reset as u8) << 3
    }
    pub fn decode(byte: u8) -> Option<Self> {
        let design = match byte & 3 {
            0 => Design::Original,
            1 if byte == 1 => Design::Isotropic,
            2 => Design::Tracker,
            3 => Design::LowNoise,
            _ => return None,
        };
        (byte < 16).then_some(Self {
            design,
            damping: byte & 4 != 0,
            reset: byte & 8 != 0,
        })
    }
}

impl Design {
    pub fn allowance(self) -> u64 {
        match self {
            Self::Tracker => 2172,
            Self::LowNoise => 1889,
            _ => ALLOWANCE,
        }
    }
    fn residual(self, settled: bool) -> f64 {
        match (self, settled) {
            (Self::Tracker, true) => 432.,
            (Self::LowNoise, true) => 149.,
            (Self::LowNoise, false) => 769.,
            _ => RESIDUAL,
        }
    }
    fn white(self) -> f64 {
        if self == Self::LowNoise {
            0.005 / 60.
        } else {
            WHITE
        }
    }
    fn walk<S: nav::Sqrt>(self) -> f64 {
        let gm = match self {
            Self::Tracker => 0.3,
            Self::LowNoise => 0.03,
            _ => return WALK,
        };
        gm * S::sqrt(1. / 3600. + 2. / 100.) / 3600.
    }
    pub fn config<S: nav::Sqrt>(self) -> mekf::Config {
        let axes = match self {
            Self::Isotropic => return mekf::Config::default(),
            Self::Original => [5.8, 5.8, 38.4],
            _ => [1.2, 1.2, 0.8],
        };
        mekf::Config::new(
            axes.map(|x: f64| (x / 3600.).to_radians()),
            self.white().to_radians(),
            self.walk::<S>().to_radians(),
            10_000_000,
        )
        .unwrap()
    }
}

#[derive(Clone, Copy)]
pub struct Inbox {
    pub packet: mekf::Packet,
    pub second: Pair,
    pub wheel: Option<Feedback>,
}

#[derive(Clone, Copy, Default, Debug)]
pub struct Forecast {
    pub drift: [u64; 11],
    pub rate: u64,
    pub trial: Trial,
    pub settled: bool,
}

impl Forecast {
    fn new<S: nav::Sqrt>(state: &mekf::State, k: u64, trial: Trial, settled: bool) -> Self {
        let variance = state.p[3..]
            .iter()
            .map(|row| row[3..].iter().map(|x| x.abs()).sum::<f64>())
            .fold(0., f64::max);
        let linear = 3.77 * S::sqrt(variance).to_degrees() * 1e6 + trial.design.residual(settled);
        let white = trial.design.white();
        let white = white * white;
        let walk = trial.design.walk::<S>();
        let walk = walk * walk;
        let up = |x: f64| (x as u64).saturating_add(1);
        Self {
            trial,
            settled,
            rate: up(linear + 3.77e6 * S::sqrt(white + 10. * walk)),
            drift: core::array::from_fn(|j| {
                let t = j as f64;
                if j == 0 {
                    k
                } else {
                    k.saturating_add(up(
                        t * linear + 3.77e6 * S::sqrt(t * white + t * t * t * walk / 3.)
                    ))
                }
            }),
        }
    }
}

pub struct Candidate<S: nav::Sqrt> {
    filter: mekf::Filter<S>,
    pair: Option<PairMonitor>,
    trial: Trial,
    previous: [f64; 4],
    sim: Observation<S>,
}
pub struct Sample {
    pub estimate: mekf::Output,
    pub paired: mekf::monitor::Evidence,
    pub tick: Tick,
    pub forecast: Forecast,
    pub output: Output,
}
impl<S: nav::Sqrt + mekf::Sqrt> Candidate<S> {
    pub fn new(
        epoch: ScenarioEpoch,
        prior: &nav::Prior,
        paired: bool,
        trial: Trial,
    ) -> Result<Self, IntegrationError> {
        let cfg = trial.design.config::<S>();
        Ok(Self {
            trial,
            previous: [0.; 4],
            filter: mekf::Filter::new(cfg),
            pair: paired.then(PairMonitor::default),
            sim: Observation::new(epoch, prior, Precision::Like)?,
        })
    }
    #[cold]
    #[inline(never)]
    fn reset_sensors(&mut self) {
        self.filter = mekf::Filter::new(self.trial.design.config::<S>());
        if let Some(pair) = &mut self.pair {
            pair.reset();
        }
    }

    #[inline(never)]
    fn forecast(&self, tick: &Tick) -> Forecast {
        let project = |settled| {
            Forecast::new::<S>(self.filter.current(), tick.bound_udeg, self.trial, settled)
        };
        if matches!(self.trial.design, Design::Tracker | Design::LowNoise)
            && tracking::small_command(self.previous)
        {
            let local = project(true);
            if tracking::settled::<S>(tick, &local) {
                return local;
            }
        }
        project(false)
    }

    pub fn fused(&self) -> Option<u64> {
        self.filter.fused()
    }
    pub fn step(
        &mut self,
        input: Inbox,
        fix: Option<&nav::Fix>,
        frame: Option<&mut shadow::Frame>,
    ) -> Result<Sample, IntegrationError> {
        let p = input.packet;
        if self.trial.reset && p.now == 300 * SECOND {
            self.reset_sensors();
        }
        let (mut estimate, paired) = if let Some(pair) = &mut self.pair {
            pair.tick(&mut self.filter, p, input.second)
        } else {
            (self.filter.tick(p), Default::default())
        };
        if estimate.event == mekf::Event::Old || self.pair.is_some() && paired.count == 0 {
            estimate.message.valid = false
        }
        let now = p.now;
        let tick = Tick {
            now,
            arrival: now,
            attitude: TagV1 {
                sample: Scenario(now),
                valid_through: Scenario(now),
                source: Source::RecordedEstimate,
                quality: if estimate.message.valid {
                    Quality::Valid
                } else {
                    Quality::Invalid
                },
            },
            bound_udeg: estimate
                .bound_udeg
                .saturating_add(self.trial.design.allowance()),
            estimate: estimate.message.value,
            feedback: input.wheel,
            rotor: None,
            drive: None,
            missed: false,
            reference: [1., 0., 0., 0., 0., 0., 0., 0., 0., 0.].into(),
        };
        let forecast = if frame.is_some() {
            self.forecast(&tick)
        } else {
            Forecast::default()
        };
        // The damping comparison uses the wheel sum at the start of
        // every hold. A cached sample cannot establish this premise.
        let require_current =
            self.trial.damping || matches!(self.trial.design, Design::Tracker | Design::LowNoise);
        let guided = !require_current
            || input
                .wheel
                .is_some_and(|w| w.sample == now && w.arrival == now);
        let navigation = self.sim.navigate(&tick, fix, true)?;
        let output = self.sim.finish(
            &tick,
            navigation,
            frame,
            Tracking::Fixed(Some(&forecast)),
            guided,
        )?;
        self.previous = output.command.limited;
        Ok(Sample {
            estimate,
            paired,
            tick,
            forecast,
            output,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn validated_selectors() {
        for n in 0..=255 {
            let trial = Trial::decode(n);
            assert_eq!(trial.is_some(), n < 16 && (n == 1 || n % 4 != 1));
            if let Some(t) = trial {
                assert_eq!(t.selector(), n);
            }
        }
    }
}
