//! Rank eligible offers for one failed activity. The caller supplies unique
//! IDs and projected evidence, then decides whether to accept the winner.
//! No schedule or inventory is modified.

use crate::{Error, Number};
use std::cmp::Ordering;
use Number::{Float, Integer};

/// Costs for a single proposed change, independent of completed repair terms.
#[derive(Debug, Clone, Copy)]
pub struct Weights {
    pub churn: Number,
    pub movement_per_second: Number,
    pub risk: Number,
}

#[derive(Debug, Clone, Copy)]
pub struct Offer<'a> {
    pub id: &'a [u8],
    pub semantic_match: bool,
    pub score: Number,
    pub start_s: Number,
    pub station_pressure: bool,
    pub intent_pressure: bool,
    pub contention_pressure: bool,
    /// Required and selected capacity-adjusted volume in MB, when known.
    pub link_mb: Option<(Number, Number)>,
    /// No resource summaries and a projection with zero risks are distinct.
    pub resource_risks: Option<u64>,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Evaluation {
    pub churn_s: Number,
    pub churn_penalty: Number,
    pub move_penalty: Number,
    pub station_penalty: Number,
    pub intent_penalty: Number,
    pub contention_penalty: Number,
    pub link_penalty: Number,
    pub resource_penalty: Number,
    /// Required minus selected MB, absent without link evidence. A negative
    /// difference becomes +0.0. Exact zero retains its numeric kind and sign.
    pub shortfall_mb: Option<Number>,
    pub score: Number,
}

#[derive(Debug, PartialEq)]
pub struct Ranking {
    /// Evaluations in input order.
    pub rows: Vec<Evaluation>,
    /// Input indices, best first. Empty for no offers.
    pub order: Vec<usize>,
}

fn pressure_penalty(cost: Number) -> Result<Number, Error> {
    if cost.compare(Integer(0))?.is_eq() {
        Ok(Float(0.0))
    } else {
        Ok(cost.negative()?)
    }
}

fn evaluate(source_s: Number, weights: Weights, offer: &Offer<'_>) -> Result<Evaluation, Error> {
    let churn_s = match offer.start_s.minus(source_s)? {
        Integer(i) => Integer(i.checked_abs().ok_or(Error::Overflow)?),
        Float(f) => Float(f.abs()),
    };
    let shortfall_mb = offer
        .link_mb
        .map(|(required, selected)| -> Result<_, Error> {
            let delta = required.minus(selected)?;
            Ok(if delta.compare(Integer(0))?.is_lt() {
                Float(0.0)
            } else {
                delta
            })
        })
        .transpose()?;
    let pressure = |active| if active { weights.risk } else { Float(0.0) };
    let station = pressure(offer.station_pressure);
    let intent = pressure(offer.intent_pressure);
    let contention = pressure(offer.contention_pressure);
    let link = pressure(shortfall_mb.is_some_and(|value| value.as_f64() > 0.0));
    let resource = match offer.resource_risks {
        Some(n) => Integer(i64::try_from(n).map_err(|_| Error::Overflow)?).times(weights.risk)?,
        None => Float(0.0),
    };
    // Subtract each unsigned cost in policy order. Summing the exported
    // penalties would change rounding, integer promotion and signed zeros.
    let base = offer.score.minus(weights.churn)?;
    let movement = churn_s.times(weights.movement_per_second)?;
    let score = base
        .minus(movement)?
        .minus(station)?
        .minus(intent)?
        .minus(contention)?
        .minus(link)?
        .minus(resource)?;
    Ok(Evaluation {
        churn_s,
        churn_penalty: weights.churn.negative()?,
        move_penalty: movement.negative()?,
        station_penalty: pressure_penalty(station)?,
        intent_penalty: pressure_penalty(intent)?,
        contention_penalty: pressure_penalty(contention)?,
        link_penalty: pressure_penalty(link)?,
        resource_penalty: pressure_penalty(resource)?,
        shortfall_mb,
        score,
    })
}

/// Prefer a semantic match, then maximum score, minimum churn, earliest
/// start and bytewise ID. Equal keys retain their original order.
/// Returns an error on non-finite numbers or an unrepresentable integer.
pub fn rank(source_s: Number, weights: Weights, offers: &[Offer<'_>]) -> Result<Ranking, Error> {
    for value in [
        source_s,
        weights.churn,
        weights.movement_per_second,
        weights.risk,
    ] {
        value.finite()?;
    }
    let rows = offers
        .iter()
        .map(|offer| evaluate(source_s, weights, offer))
        .collect::<Result<Vec<_>, _>>()?;
    let mut order: Vec<_> = (0..offers.len()).collect();
    fn compare(a: Number, b: Number) -> Ordering {
        a.compare(b).expect("evaluation checked all sort keys")
    }
    order.sort_by(|&a, &b| {
        offers[b]
            .semantic_match
            .cmp(&offers[a].semantic_match)
            .then_with(|| compare(rows[b].score, rows[a].score))
            .then_with(|| compare(rows[a].churn_s, rows[b].churn_s))
            .then_with(|| compare(offers[a].start_s, offers[b].start_s))
            .then_with(|| offers[a].id.cmp(offers[b].id))
    });
    Ok(Ranking { rows, order })
}

#[cfg(test)]
mod tests {
    use super::*;

    const FREE: Weights = Weights {
        churn: Integer(0),
        movement_per_second: Integer(0),
        risk: Integer(0),
    };
    const A: Offer<'static> = Offer {
        id: b"a",
        semantic_match: false,
        score: Integer(10),
        start_s: Integer(5),
        station_pressure: false,
        intent_pressure: false,
        contention_pressure: false,
        link_mb: None,
        resource_risks: None,
    };

    #[test]
    fn every_cost_and_optional_shortfall() {
        let weights = Weights {
            churn: Integer(3),
            movement_per_second: Float(0.5),
            risk: Integer(-2),
        };
        let offer = Offer {
            station_pressure: true,
            intent_pressure: true,
            contention_pressure: true,
            link_mb: Some((Integer(15), Integer(9))),
            resource_risks: Some(3),
            ..A
        };
        let result = rank(
            Integer(1),
            weights,
            &[
                offer,
                A,
                Offer {
                    link_mb: Some((Integer(2), Float(3.0))),
                    ..A
                },
            ],
        )
        .unwrap();
        assert_eq!(
            result.rows[0],
            Evaluation {
                churn_s: Integer(4),
                churn_penalty: Integer(-3),
                move_penalty: Float(-2.0),
                station_penalty: Integer(2),
                intent_penalty: Integer(2),
                contention_penalty: Integer(2),
                link_penalty: Integer(2),
                resource_penalty: Integer(6),
                shortfall_mb: Some(Integer(6)),
                score: Float(19.0)
            }
        );
        assert_eq!(result.rows[1].shortfall_mb, None);
        assert_eq!(result.rows[2].shortfall_mb, Some(Float(0.0)));
        assert_eq!(result.rows[2].link_penalty, Float(0.0));
    }

    #[test]
    fn zero_kinds_and_subtraction_order() {
        let all = Offer {
            station_pressure: true,
            intent_pressure: true,
            contention_pressure: true,
            link_mb: Some((Integer(2), Integer(1))),
            resource_risks: Some(0),
            ..A
        };
        let r = rank(
            Integer(5),
            FREE,
            &[
                all,
                Offer {
                    resource_risks: None,
                    ..all
                },
            ],
        )
        .unwrap();
        assert_eq!(r.rows[0].score, Integer(10));
        assert_eq!(r.rows[1].score, Float(10.0));
        let zero = Weights {
            churn: Float(0.0),
            movement_per_second: Float(0.0),
            risk: Float(-0.0),
        };
        let row = rank(Integer(5), zero, &[all]).unwrap().rows[0];
        for n in [row.churn_penalty, row.move_penalty] {
            assert_eq!(n.as_f64().to_bits(), (-0.0_f64).to_bits());
        }
        for n in [
            row.station_penalty,
            row.intent_penalty,
            row.contention_penalty,
            row.link_penalty,
            row.resource_penalty,
        ] {
            assert_eq!(n.as_f64().to_bits(), 0);
        }
        let big = Float(1e20);
        let r = rank(
            Integer(4),
            Weights {
                churn: big,
                movement_per_second: Integer(1),
                ..FREE
            },
            &[Offer { score: big, ..A }],
        )
        .unwrap();
        assert_eq!(r.rows[0].score, Float(-1.0));
    }

    #[test]
    fn precedence_stable_ties_and_mixed_starts() {
        let offers = [
            Offer { id: b"z", ..A },
            A,
            Offer {
                start_s: Float(5.0),
                ..A
            },
            Offer {
                start_s: Integer(7),
                ..A
            },
            Offer {
                start_s: Integer(6),
                ..A
            },
            Offer {
                score: Integer(11),
                ..A
            },
            Offer {
                semantic_match: true,
                score: Integer(-1),
                ..A
            },
        ];
        assert_eq!(
            rank(Integer(6), FREE, &offers).unwrap().order,
            [6, 5, 4, 1, 2, 0, 3]
        );
        assert!(rank(Integer(0), FREE, &[]).unwrap().order.is_empty());
        let exact = 9_007_199_254_740_993;
        let offers = [
            Offer {
                start_s: Integer(exact),
                ..A
            },
            Offer {
                start_s: Float(exact as f64),
                ..A
            },
        ];
        assert_eq!(rank(Integer(0), FREE, &offers).unwrap().order, [1, 0]);
    }

    #[test]
    fn checked_failures() {
        for offer in [
            Offer {
                start_s: Integer(i64::MIN),
                ..A
            },
            Offer {
                resource_risks: Some(u64::MAX),
                ..A
            },
            Offer {
                link_mb: Some((Integer(i64::MAX), Integer(-1))),
                ..A
            },
        ] {
            assert_eq!(rank(Integer(0), FREE, &[offer]), Err(Error::Overflow));
        }
        for offer in [
            Offer {
                score: Float(f64::NAN),
                ..A
            },
            Offer {
                start_s: Float(f64::INFINITY),
                ..A
            },
            Offer {
                link_mb: Some((Float(f64::NAN), Integer(1))),
                ..A
            },
        ] {
            assert_eq!(rank(Integer(0), FREE, &[offer]), Err(Error::NonFinite));
        }
    }
}
