#![no_std]
//! Chronological planning changes for one spacecraft. The caller selects and orders
//! activities, including zero-effect rows. Missing state stays unknown, even when
//! a capacity is known. A planned transfer is never confirmation of service.

use orbital_data_storage_recorder::instant_mb;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Error {
    NonFinite,
    Negative,
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::NonFinite => f.write_str("non-finite resource projection value"),
            Self::Negative => f.write_str("negative resource usage, capacity or traffic"),
        }
    }
}

impl core::error::Error for Error {}

/// Decimal MB and watt-hours. Initial usage may exceed capacity.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Initial {
    pub storage_used_mb: Option<f64>,
    pub storage_capacity_mb: Option<f64>,
    pub downlink_capacity_mb: Option<f64>,
    pub battery_used_wh: Option<f64>,
    pub battery_capacity_wh: Option<f64>,
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Step {
    pub produced_mb: f64,
    pub offered_mb: f64,
    /// Consumption minus generation, before the lower clamp.
    pub battery_delta_wh: f64,
}

/// State after one activity and its local evidence. Margins are fractions.
/// Downlink usage accumulates offers, irrespective of recorder availability.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Row {
    pub storage_used_mb: Option<f64>,
    pub available_mb: Option<f64>,
    pub delivered_mb: f64,
    pub overflow_mb: Option<f64>,
    pub unused_mb: f64,
    pub storage_delta_mb: f64,
    pub storage_margin: Option<f64>,
    pub downlink_used_mb: f64,
    pub downlink_margin: Option<f64>,
    pub shortfall_mb: Option<f64>,
    pub battery_used_wh: Option<f64>,
    pub state_of_charge: Option<f64>,
    pub overuse_wh: Option<f64>,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Projection {
    state: Initial,
    demand: f64,
    overflow: Option<f64>,
}

fn finite(x: f64) -> Result<f64, Error> {
    if x.is_finite() {
        Ok(x)
    } else {
        Err(Error::NonFinite)
    }
}

fn amount(x: f64) -> Result<(), Error> {
    if finite(x)? < 0.0 {
        Err(Error::Negative)
    } else {
        Ok(())
    }
}

// Preserve the first operand on ties, including signed zeros.
fn lower(x: f64) -> f64 {
    if x < 0.0 { 0.0 } else { x }
}
fn min(x: f64, y: f64) -> f64 {
    if x <= y { x } else { y }
}

fn margin(cap: Option<f64>, used: Option<f64>) -> Result<Option<f64>, Error> {
    cap.filter(|c| *c > 0.0)
        .zip(used)
        .map(|(c, u)| finite((c - u) / c).map(lower))
        .transpose()
}

impl Projection {
    pub fn new(state: Initial) -> Result<Self, Error> {
        for x in [
            state.storage_used_mb,
            state.storage_capacity_mb,
            state.downlink_capacity_mb,
            state.battery_used_wh,
            state.battery_capacity_wh,
        ]
        .into_iter()
        .flatten()
        {
            amount(x)?;
        }
        let overflow = state
            .storage_used_mb
            .zip(state.storage_capacity_mb)
            .map(|(s, c)| if s > c { s - c } else { 0.0 });
        Ok(Self {
            state,
            demand: 0.0,
            overflow,
        })
    }

    pub fn storage_used_mb(&self) -> Option<f64> {
        self.state.storage_used_mb
    }
    pub fn battery_used_wh(&self) -> Option<f64> {
        self.state.battery_used_wh
    }
    pub fn downlink_used_mb(&self) -> f64 {
        self.demand
    }
    /// Includes initial excess, even for an empty history.
    pub fn overflow_mb(&self) -> Option<f64> {
        self.overflow
    }

    /// Apply one simultaneous change. Errors leave all accumulators unchanged.
    pub fn advance(&mut self, step: Step) -> Result<Row, Error> {
        let Step {
            produced_mb: made,
            offered_mb: offer,
            battery_delta_wh,
        } = step;
        amount(made)?;
        amount(offer)?;
        finite(battery_delta_wh)?;
        let st = self.state;
        let battery = st
            .battery_used_wh
            .map(|b| finite(b + battery_delta_wh).map(lower))
            .transpose()?;
        let before = st.storage_used_mb;
        let (fill, delivered, loss, unused) = match (before, st.storage_capacity_mb) {
            (Some(s), Some(c)) => {
                // Clamp again after each decimal-MB round trip. Initial excess is
                // charged separately, not as new loss on the first activity.
                let r = instant_mb(min(s, c), c, made, offer).map_err(|_| Error::NonFinite)?;
                (Some(r.fill), r.delivered, Some(r.overflow), r.empty)
            }
            (Some(s), None) => {
                let sent = min(offer, lower(finite(s + made)?));
                (
                    Some(lower(finite(s + (made - sent))?)),
                    sent,
                    None,
                    lower(offer - sent),
                )
            }
            (None, _) => (None, offer, None, 0.0),
        };
        let overflow = self
            .overflow
            .zip(loss)
            .map(|(total, x)| finite(x + total))
            .transpose()?;
        let lost = loss.unwrap_or(0.0);
        let available = before
            .map(|s| finite(s + (made - lost)).map(lower))
            .transpose()?;
        let demand = finite(self.demand + offer)?;
        let row = Row {
            storage_used_mb: fill,
            available_mb: available,
            delivered_mb: delivered,
            overflow_mb: loss,
            unused_mb: unused,
            storage_delta_mb: finite(made - delivered - lost)?,
            storage_margin: margin(st.storage_capacity_mb, fill)?,
            downlink_used_mb: demand,
            downlink_margin: margin(st.downlink_capacity_mb, Some(demand))?,
            shortfall_mb: st.downlink_capacity_mb.map(|c| lower(demand - c)),
            battery_used_wh: battery,
            state_of_charge: margin(st.battery_capacity_wh, battery)?.map(|x| min(x, 1.0)),
            overuse_wh: battery
                .zip(st.battery_capacity_wh)
                .map(|(b, c)| lower(b - c)),
        };
        self.state.storage_used_mb = fill;
        self.state.battery_used_wh = battery;
        self.demand = demand;
        self.overflow = overflow;
        Ok(row)
    }
}
