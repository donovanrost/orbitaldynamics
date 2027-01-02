use super::*;
use observer::Observer;
use sim::{Decision, Feedback, Tick};
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum Mode {
    Active,
    Terminal,
    Stale,
    Invalid,
    Suppressed,
    Recovering,
}
#[derive(Default)]
pub struct Command {
    pub body: V,
    pub reaction: V,
    pub requested: [f64; 4],
    pub limited: [f64; 4],
    pub clips: [control::Clips; 4],
}
pub struct Policy<'a> {
    pub gate: &'a mut advisory::Gate,
    pub epoch: tag::ScenarioEpoch,
    pub inputs: [&'static str; 2],
    pub config: control::Config<'a>,
    pub observer: Option<Observer<'a>>,
    pub trace: &'a mut Trace,
    pub started: bool,
    pub remaining: u8,
    pub duration: u64,
}
impl Policy<'_> {
    fn select(&mut self, t: Tick) -> Mode {
        use Mode::*;
        // An estimate fault alone pauses recovery. A wheel fault restarts it,
        // even when the same tick also lacks an estimate.
        if self.started && t.gate.wheels != Feedback::Fresh {
            self.remaining = 2;
        }
        if t.hold_ns == 0 {
            return Terminal;
        }
        if !t.estimate.valid {
            return Invalid;
        }
        if t.estimate.sample != t.now_ns {
            return Stale;
        }
        if !t.gate.estimate_valid {
            return Invalid;
        }
        if !t.gate.ready() {
            return Suppressed;
        }
        if self.remaining == 2 {
            self.remaining = 1;
            return Recovering;
        }
        self.started = true;
        self.remaining = 0;
        Active
    }
}
impl sim::Controller for Policy<'_> {
    fn tick(&mut self, t: Tick, request: &mut [f64]) -> Result<Decision, Error> {
        let now = t.now_ns;
        let k = self.trace.estimates.len() as u64;
        assert_eq!(now, (k * T).min(self.duration));
        assert_eq!(t.hold_ns, (self.duration - now).min(T));
        assert_eq!(t.elapsed_ns, now - k.saturating_sub(1) * T);
        let m = t.estimate;
        if m.sample > m.arrival || m.arrival > now {
            return Err(TIME);
        }
        let minute = self
            .observer
            .as_mut()
            .map(|o| o.navigate(now))
            .transpose()?
            .flatten();
        let mode = self.select(t);
        let mut c = Command::default();
        if matches!(mode, Mode::Active | Mode::Terminal) && t.gate.ready() {
            let held = control::Held {
                command_nm: &mut c.body,
                predicted_reaction_nm: &mut c.reaction,
                requested_nm: &mut c.requested,
                limited_nm: &mut c.limited,
                clips: &mut c.clips,
                trace: None,
            };
            control::prepare(
                &self.config,
                &m.value,
                control::Demand::Track(t.reference.unwrap()),
                t.wheels.unwrap().value,
                control::Interval {
                    elapsed_s: t.elapsed_ns as f64 / 1e9,
                    hold_s: t.hold_ns as f64 / 1e9,
                },
                held,
            )?
            .evaluate(&mut [control::Staged::default(); 4])?;
        }
        request.copy_from_slice(&c.requested);
        if now == 365 * T {
            self.gate.reconnect();
        }
        let assessment = if now == 300 * T || now == 360 * T {
            self.observer
                .as_ref()
                .map(|o| o.frame(now, m, mode == Mode::Active))
                .transpose()?
                .map(|(mut frame, coverage)| {
                    let inputs = if now == 300 * T {
                        ["ok"; 2]
                    } else {
                        self.inputs
                    };
                    let binding = evidence::Evidence::read(self.epoch, now, inputs)
                        .bind(self.epoch, &mut frame);
                    self.gate.assess(now, &mut frame, binding)?;
                    // Legacy audit only. Never submit this raw decision to the gate.

                    Ok::<_, Error>(observer::Assessment {
                        decision: shadow::decide(&shadow::prepare(&frame)),
                        frame,
                        coverage,
                    })
                })
                .transpose()?
        } else {
            None
        };
        self.trace
            .push(t, mode, c, self.remaining, minute, assessment);
        Ok(match mode {
            Mode::Active => Decision::Active,
            Mode::Terminal => Decision::Terminal,
            _ => Decision::Suppressed,
        })
    }
}
