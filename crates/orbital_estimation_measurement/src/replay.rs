use crate::{finite, integrated_rate, Endpoint, Error, Fix, Invalid, Kind, Prediction, State};

/// Observed minus predicted. Exact half periods round away from zero.
pub fn residual(observed: f64, predicted: f64, period: Option<f64>) -> Result<f64, Error> {
    let d = finite(observed - predicted)?;
    match period {
        None | Some(0.) => Ok(d),
        Some(p) if p.is_finite() && p > 0. => {
            // The ground round returns an integer, whose zero has no sign.
            let turns = finite(d / p)?.round();
            if turns == 0. {
                Ok(d)
            } else {
                finite(d - p * turns)
            }
        }
        _ => Err(Error::Malformed),
    }
}

#[derive(Clone, Copy, Debug)]
pub enum Model<'a> {
    Position(&'a Fix<3>),
    Pv(&'a Fix<6>),
    Station {
        kind: Kind,
        at: Endpoint<'a>,
        observed: &'a [f64],
    },
    IntegratedRate {
        start: Endpoint<'a>,
        end: Endpoint<'a>,
        seconds: f64,
        observed: f64,
    },
}

/// Indices refer to the caller's ordered state table. Supply empty bias or
/// period slices for uncorrected or non-periodic observations.
pub struct Observation<'a> {
    pub enabled: bool,
    pub model: Model<'a>,
    pub indices: &'a [usize],
    pub biases: &'a [f64],
    pub periods: &'a [Option<f64>],
}

#[derive(Debug)]
pub enum Outcome {
    Disabled,
    Invalid(Invalid),
    Evaluated {
        prediction: Prediction,
        residuals: Vec<f64>,
    },
}

fn identity(state: State, n: usize) -> Prediction {
    let start = (0..n)
        .map(|i| {
            let mut h = [0.; 6];
            h[i] = 1.;
            h
        })
        .collect();
    Prediction {
        values: state[..n].to_vec(),
        start,
        end: None,
        light_times: vec![],
    }
}

impl Observation<'_> {
    fn evaluate(&self, states: &[State]) -> Result<Outcome, Error> {
        if !self.enabled {
            return Ok(Outcome::Disabled);
        }
        let state = |i: usize| {
            self.indices
                .get(i)
                .and_then(|&j| states.get(j))
                .copied()
                .ok_or(Error::MissingState)
        };
        let first = state(0)?;
        let (mut prediction, observed): (_, &[f64]) = match &self.model {
            Model::Position(f) => (identity(first, 3), &f.observed),
            Model::Pv(f) => (identity(first, 6), &f.observed),
            Model::Station { kind, at, observed } => (at.evaluate(*kind, first)?, observed),
            Model::IntegratedRate {
                start,
                end,
                seconds,
                observed,
            } => {
                let second = state(1).or_else(|e| {
                    start.evaluate(Kind::Range, first)?;
                    Err(e)
                })?;
                (
                    integrated_rate((*start, first), (*end, second), *seconds)?,
                    std::slice::from_ref(observed),
                )
            }
        };
        let n = prediction.values.len();
        if observed.len() != n
            || self.indices.len() != 1 + usize::from(prediction.end.is_some())
            || [self.biases.len(), self.periods.len()]
                .iter()
                .any(|&len| len != 0 && len != n)
        {
            return Err(Error::Malformed);
        }
        let mut residuals = Vec::with_capacity(n);
        for (i, (y, &z)) in prediction.values.iter_mut().zip(observed).enumerate() {
            if let Some(b) = self.biases.get(i) {
                *y = finite(*y + b)?;
            }
            residuals.push(residual(z, *y, self.periods.get(i).copied().flatten())?);
        }
        Ok(Outcome::Evaluated {
            prediction,
            residuals,
        })
    }
}

/// Dynamic invalidity is local. Structural or arithmetic failure stops at
/// the first failing zero-based observation index.
pub fn replay(rows: &[Observation<'_>], states: &[State]) -> Result<Vec<Outcome>, (usize, Error)> {
    rows.iter()
        .enumerate()
        .map(|(i, row)| match row.evaluate(states) {
            Ok(result) => Ok(result),
            Err(Error::Invalid(reason)) => Ok(Outcome::Invalid(reason)),
            Err(e) => Err((i, e)),
        })
        .collect()
}
