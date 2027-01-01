#![no_std]
//! Regulated bus power to battery energy. Positive net watts charge the store.
//! Epochs are caller seconds, energy is Wh. A violation still advances state.

#[derive(Clone, Copy, Debug)]
pub struct Store {
    pub capacity_wh: f64,
    pub reserve_wh: f64,
    pub charge_efficiency: f64,
    pub discharge_efficiency: f64,
    pub max_charge_bus_w: Option<f64>,
    pub max_discharge_bus_w: Option<f64>,
}
#[derive(Clone, Copy, Default, Debug, PartialEq)]
pub struct State {
    pub energy_wh: f64,
    pub unserved_wh: f64,
    pub curtailed_wh: f64,
}
#[derive(Clone, Copy, Debug)]
pub struct Interval {
    pub start_s: f64,
    pub end_s: f64,
    pub generation_w: Option<f64>,
    pub load_w: Option<f64>,
    pub phase_w: Option<f64>,
}
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Source {
    #[default]
    Incoming,
    Capacity,
    Computed,
}
#[derive(Clone, Copy, Default, Debug, PartialEq)]
pub struct Step {
    pub state: State,
    pub net_w: f64,
    pub accepted_w: f64,
    pub battery_w: f64,
    pub raw_wh: f64,
    pub reserve_margin_wh: f64,
    pub supply_margin_wh: f64,
    pub discharge_margin_w: Option<f64>,
    pub reserve_crossing_s: Option<f64>,
    pub energy_source: Source,
    pub minimum_source: Source,
    pub supply_source: Source,
    pub zero_deficit: bool,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Error {
    InvalidStore,
    InvalidState,
    InvalidTime,
    InvalidPower,
    UnknownPower,
    Overflow,
    ShortOutput,
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::InvalidStore => f.write_str("invalid energy store"),
            Self::InvalidState => f.write_str("invalid energy state"),
            Self::InvalidTime => f.write_str("invalid interval time"),
            Self::InvalidPower => f.write_str("invalid power"),
            Self::UnknownPower => f.write_str("unknown power"),
            Self::Overflow => f.write_str("power balance overflow"),
            Self::ShortOutput => f.write_str("power balance output too short"),
        }
    }
}

impl core::error::Error for Error {}

fn watts(x: f64) -> bool {
    (0.0..=1e12).contains(&x)
}
impl Store {
    pub fn validate(&self, s: State) -> Result<(), Error> {
        if !(self.capacity_wh > 0.
            && self.capacity_wh <= 1e15
            && (0.0..=self.capacity_wh).contains(&self.reserve_wh)
            && [self.charge_efficiency, self.discharge_efficiency]
                .into_iter()
                .all(|x| (1e-12..=1.).contains(&x))
            && self.max_charge_bus_w.is_none_or(watts)
            && self.max_discharge_bus_w.is_none_or(watts))
        {
            return Err(Error::InvalidStore);
        }
        if !(0.0..=self.capacity_wh).contains(&s.energy_wh)
            || ![s.unserved_wh, s.curtailed_wh]
                .iter()
                .all(|&x| x >= 0. && x.is_finite())
        {
            return Err(Error::InvalidState);
        }
        Ok(())
    }
    /// Rate-limited bus and battery watts before capacity clipping.
    pub fn storage_power(&self, net: f64) -> (f64, f64) {
        let available = net
            .min(self.max_charge_bus_w.unwrap_or(f64::INFINITY))
            .max(-self.max_discharge_bus_w.unwrap_or(f64::INFINITY));
        (
            available,
            if available >= 0. {
                available * self.charge_efficiency
            } else {
                available / self.discharge_efficiency
            },
        )
    }
    pub fn step(&self, state: State, i: Interval) -> Result<Step, Error> {
        let dt = i.end_s - i.start_s;
        if !dt.is_finite() || dt < 0. {
            return Err(Error::InvalidTime);
        }
        if dt == 0. {
            return self.advance(state, 0., dt);
        }
        let [Some(g), Some(l), Some(p)] = [i.generation_w, i.load_w, i.phase_w] else {
            return Err(Error::UnknownPower);
        };
        if ![g, l, p].into_iter().all(watts) {
            return Err(Error::InvalidPower);
        }
        self.advance(state, g - l - p, dt)
    }
    /// For callers with an already resolved signed bus power.
    pub fn advance(&self, state: State, net: f64, dt: f64) -> Result<Step, Error> {
        self.validate(state)?;
        if !dt.is_finite() || dt < 0. {
            return Err(Error::InvalidTime);
        }
        let e = state.energy_wh;
        if dt == 0. {
            return Ok(Step {
                state,
                raw_wh: e,
                reserve_margin_wh: e - self.reserve_wh,
                supply_margin_wh: e,
                zero_deficit: true,
                ..Step::default()
            });
        }
        if !net.is_finite() {
            return Err(Error::InvalidPower);
        }
        let (available, power) = self.storage_power(net);
        let raw = e + power * dt / 3600.;
        let cap = self.capacity_wh;
        let next = State {
            energy_wh: raw.clamp(0., cap),
            unserved_wh: state.unserved_wh
                + (available - net).max(0.) * dt / 3600.
                + (-raw).max(0.) * self.discharge_efficiency,
            curtailed_wh: state.curtailed_wh
                + (net - available).max(0.) * dt / 3600.
                + (raw - cap).max(0.) / self.charge_efficiency,
        };
        if ![power, raw, next.unserved_wh, next.curtailed_wh]
            .iter()
            .all(|x| x.is_finite())
        {
            return Err(Error::Overflow);
        }
        let source = if cap <= raw {
            Source::Capacity
        } else {
            Source::Computed
        };
        let crossing = if e < self.reserve_wh {
            Some(0.)
        } else if raw < self.reserve_wh {
            Some((e - self.reserve_wh) * 3600. / -power)
        } else {
            None
        };
        Ok(Step {
            state: next,
            net_w: net,
            accepted_w: available,
            battery_w: power,
            raw_wh: raw,
            reserve_margin_wh: e.min(next.energy_wh) - self.reserve_wh,
            supply_margin_wh: e.min(raw),
            discharge_margin_w: self.max_discharge_bus_w.map(|x| x - (-net).max(0.)),
            reserve_crossing_s: crossing,
            energy_source: source,
            minimum_source: if e <= next.energy_wh {
                Source::Incoming
            } else {
                source
            },
            supply_source: if e <= raw {
                Source::Incoming
            } else {
                Source::Computed
            },
            zero_deficit: net >= 0.,
        })
    }
}
/// First violation of each constraint across committed intervals.
#[derive(Default, Debug, PartialEq, Clone, Copy)]
pub struct Violations {
    /// First failing interval and crossing offset in seconds for each check.
    pub reserve: Option<(usize, f64)>,
    pub supply: Option<(usize, f64)>,
    pub discharge: Option<(usize, f64)>,
}
impl Violations {
    /// Record an accepted step at global index `k` using its starting state.
    pub fn record(&mut self, k: usize, previous: State, x: &Step) {
        if x.reserve_margin_wh < 0. {
            self.reserve
                .get_or_insert((k, x.reserve_crossing_s.unwrap_or(0.)));
        }
        if x.supply_margin_wh < 0. {
            self.supply
                .get_or_insert((k, previous.energy_wh * 3600. / -x.battery_w));
        }
        if x.discharge_margin_w.is_some_and(|m| m < 0.) {
            self.discharge.get_or_insert((k, 0.));
        }
    }
}

#[derive(Default, Debug, PartialEq, Clone, Copy)]
pub struct Progress {
    pub state: State,
    pub completed: usize,
    pub violations: Violations,
}
#[derive(Debug)]
pub struct Failure {
    pub error: Error,
    pub progress: Progress,
}

impl core::fmt::Display for Failure {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        write!(
            f,
            "power balance interval {} failed",
            self.progress.completed
        )
    }
}

impl core::error::Error for Failure {
    fn source(&self) -> Option<&(dyn core::error::Error + 'static)> {
        Some(&self.error)
    }
}

/// Writes only complete steps. On failure, progress.completed indexes the rejected interval.
pub fn replay(
    store: &Store,
    initial: State,
    rows: &[Interval],
    out: &mut [Step],
) -> Result<Progress, Failure> {
    let mut p = Progress {
        state: initial,
        ..Progress::default()
    };
    store
        .validate(initial)
        .map_err(|error| Failure { error, progress: p })?;
    if out.len() < rows.len() {
        return Err(Failure {
            error: Error::ShortOutput,
            progress: p,
        });
    }
    for (k, &i) in rows.iter().enumerate() {
        if k > 0 && rows[k - 1].end_s != i.start_s {
            return Err(Failure {
                error: Error::InvalidTime,
                progress: p,
            });
        }
        let x = store
            .step(p.state, i)
            .map_err(|error| Failure { error, progress: p })?;
        p.violations.record(k, p.state, &x);
        out[k] = x;
        p.state = x.state;
        p.completed += 1;
    }
    Ok(p)
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
    check::<Failure>();
};
