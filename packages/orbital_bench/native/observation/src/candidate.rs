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
}

impl Forecast {
    fn new<S: nav::Sqrt>(state: &mekf::State, k: u64) -> Self {
        let variance = state.p[3..]
            .iter()
            .map(|row| row[3..].iter().map(|x| x.abs()).sum::<f64>())
            .fold(0., f64::max);
        let linear = 3.77 * S::sqrt(variance).to_degrees() * 1e6 + RESIDUAL;
        let white = WHITE * WHITE;
        let walk = WALK * WALK;
        let up = |x: f64| (x as u64).saturating_add(1);
        Self {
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
        reference: bool,
    ) -> Result<Self, IntegrationError> {
        let cfg = if reference {
            mekf::Config::default()
        } else {
            mekf::Config::new(
                [5.8, 5.8, 38.4].map(|x: f64| (x / 3600.).to_radians()),
                WHITE.to_radians(),
                WALK.to_radians(),
                10_000_000,
            )
            .unwrap()
        };
        Ok(Self {
            filter: mekf::Filter::new(cfg),
            pair: paired.then(PairMonitor::default),
            sim: Observation::new(epoch, prior, Precision::Like)?,
        })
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
            bound_udeg: estimate.bound_udeg.saturating_add(ALLOWANCE),
            estimate: estimate.message.value,
            feedback: input.wheel,
            rotor: None,
            drive: None,
            missed: false,
            reference: [1., 0., 0., 0., 0., 0., 0., 0., 0., 0.].into(),
        };
        let forecast = if frame.is_some() {
            Forecast::new::<S>(self.filter.current(), tick.bound_udeg)
        } else {
            Forecast::default()
        };
        let output = self.sim.advance(&tick, fix, frame, Some(&forecast))?;
        Ok(Sample {
            estimate,
            paired,
            tick,
            forecast,
            output,
        })
    }
}
