use super::{Bus, Failure, Field, State, Step};
use orbital_mission_analysis_mesh::{Mesh, midpoint};
use orbital_mission_analysis_solar::orbit::{Direct, Refusal};

/// Carry a latch only within a load segment. Keep group order stable on restart.
#[derive(Debug, Clone, PartialEq)]
pub struct Progress {
    pub state: State,
    pub latch: usize,
    pub shed_wh: Vec<f64>,
    pub total_wh: f64,
}

#[derive(Debug, PartialEq)]
pub struct FirstShed {
    pub start_s: f64,
    pub end_s: f64,
    pub low_soc: f64,
    pub amount_wh: f64,
    pub groups_wh: Vec<f64>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Stop {
    EpochResolution,
    SolarInput,
    Battery(Failure),
}

impl core::fmt::Display for Stop {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::EpochResolution => f.write_str("insufficient epoch resolution"),
            Self::SolarInput => f.write_str("invalid solar input"),
            Self::Battery(_) => f.write_str("battery replay failed"),
        }
    }
}

impl core::error::Error for Stop {
    fn source(&self) -> Option<&(dyn core::error::Error + 'static)> {
        match self {
            Self::Battery(cause) => Some(cause),
            Self::EpochResolution | Self::SolarInput => None,
        }
    }
}

/// No part of the attempted replay may be published.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Abort {
    Initial,
    /// Orbit, Sun, phase rotation, shadow projection or string regrouping failed.
    GeometryOrWiring,
}

impl core::fmt::Display for Abort {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Initial => f.write_str("invalid initial state"),
            Self::GeometryOrWiring => f.write_str("invalid geometry or wiring"),
        }
    }
}

impl core::error::Error for Abort {}

#[derive(Debug, PartialEq)]
pub struct Summary {
    pub progress: Progress,
    pub completed: usize,
    pub last_s: f64,
    /// None on completion. The refused interval starts at last_s.
    pub stop: Option<Stop>,
    pub first: Option<FirstShed>,
    pub worst_wh: f64,
    pub low_soc: f64,
    /// Minimum and maximum pack voltage at accepted piece boundaries.
    pub voltage_v: Option<(f64, f64)>,
    pub shadow_s: Vec<f64>,
    pub partial: usize,
}

impl Bus<'_> {
    /// Replay a constant load on the supplied mesh. The observer sees only
    /// accepted intervals (end epoch in seconds, step), but must discard all
    /// observations if a later geometry or wiring failure aborts the call.
    pub fn replay(
        &self,
        mesh: &Mesh,
        mut source: Direct<'_>,
        initial: Progress,
        mut observe: impl FnMut(f64, &Step),
    ) -> Result<Summary, Abort> {
        if initial.shed_wh.len() != self.groups.len() || initial.state.soc < self.m.cell().reserve {
            return Err(Abort::Initial);
        }
        let times = mesh.epochs();
        let mut result = Summary {
            low_soc: initial.state.soc,
            progress: initial,
            completed: 0,
            last_s: times[0],
            stop: None,
            first: None,
            worst_wh: 0.,
            voltage_v: None,
            shadow_s: Vec::new(),
            partial: 0,
        };
        let mut field = Field::default();
        let mut shed = vec![0.; self.groups.len()];
        for &end in &times[1..] {
            let Some(t) = midpoint(result.last_s, end) else {
                result.stop = Some(Stop::EpochResolution);
                break;
            };
            match source.evaluate(t, &mut field) {
                Err(Refusal::Abort) => return Err(Abort::GeometryOrWiring),
                Err(Refusal::SolarInput) => {
                    result.stop = Some(Stop::SolarInput);
                    break;
                }
                Ok(()) => {}
            }
            let dt = end - result.last_s;
            let step = match self.advance(
                &field,
                result.progress.state,
                result.progress.latch,
                dt,
                &mut shed,
            ) {
                Ok(step) => step,
                Err(reason) => {
                    result.stop = Some(Stop::Battery(reason));
                    break;
                }
            };
            result.commit(end, &step, &shed);
            source.commit(dt);
            observe(end, &step);
        }
        (result.shadow_s, result.partial) = source.into_shadow();
        Ok(result)
    }
}

impl Summary {
    fn commit(&mut self, end: f64, step: &Step, shed: &[f64]) {
        let amount = shed.iter().sum::<f64>();
        if amount > 0. && self.first.is_none() {
            self.first = Some(FirstShed {
                start_s: self.last_s,
                end_s: end,
                low_soc: step.low_soc,
                amount_wh: amount,
                groups_wh: shed.to_vec(),
            });
        }
        self.progress.total_wh += amount;
        self.worst_wh = self.worst_wh.max(amount);
        for (s, &w) in self.progress.shed_wh.iter_mut().zip(shed) {
            *s += w
        }
        let (min, max) = self.voltage_v.unwrap_or((step.min_v, step.max_v));
        self.voltage_v = Some((min.min(step.min_v), max.max(step.max_v)));
        self.progress.latch = step.exit.latch;
        self.progress.state = step.state;
        self.low_soc = self.low_soc.min(step.low_soc);
        self.completed += 1;
        self.last_s = end;
    }
}
