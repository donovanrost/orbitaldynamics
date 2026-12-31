use orbital_replanning_repair::replacement::{rank, Offer, Weights};
use rustler::{Binary, Encoder, Error::BadArg, NifResult, Term};

use super::{overflow, Value};

#[rustler::nif]
fn rank_small(batch: Term) -> NifResult<Term> {
    run(batch, 128, 16384)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn rank_large(batch: Term) -> NifResult<Term> {
    run(batch, usize::MAX, usize::MAX)
}

type Input<'a> = (
    Binary<'a>,
    bool,
    Value,
    Value,
    (bool, bool, bool),
    Option<(Value, Value)>,
    Option<u64>,
);

fn run(batch: Term, limit: usize, mut bytes: usize) -> NifResult<Term> {
    let env = batch.get_env();
    let (source, (churn, movement, risk), mut rows): (Value, (Value, Value, Value), Term) =
        batch.decode()?;
    let weights = Weights {
        churn: churn.0,
        movement_per_second: movement.0,
        risk: risk.0,
    };
    let mut offers = Vec::new();
    while !rows.is_empty_list() {
        if offers.len() >= limit {
            return Err(BadArg);
        }
        let (head, tail) = rows.list_get_cell()?;
        let (
            id,
            semantic_match,
            score,
            start,
            (station_pressure, intent_pressure, contention_pressure),
            link,
            resource_risks,
        ): Input = head.decode()?;
        bytes = bytes.checked_sub(id.len()).ok_or(BadArg)?;
        offers.push(Offer {
            id: id.as_slice(),
            semantic_match,
            score: score.0,
            start_s: start.0,
            station_pressure,
            intent_pressure,
            contention_pressure,
            link_mb: link.map(|(a, b)| (a.0, b.0)),
            resource_risks,
        });
        rows = tail;
    }
    match rank(source.0, weights, &offers) {
        Err(super::Error::Overflow) => Ok(overflow().encode(env)),
        Err(super::Error::NonFinite) => Err(BadArg),
        Ok(ranking) => {
            let mut result = Term::list_new_empty(env);
            for index in ranking.order.into_iter().rev() {
                let row = ranking.rows[index];
                let pressures = (
                    Value(row.station_penalty),
                    Value(row.intent_penalty),
                    Value(row.contention_penalty),
                    Value(row.link_penalty),
                    Value(row.resource_penalty),
                );
                let values = (
                    Value(row.churn_s),
                    Value(row.churn_penalty),
                    Value(row.move_penalty),
                    pressures,
                    Value(row.score),
                );
                result =
                    result.list_prepend((index, values, row.shortfall_mb.map(Value)).encode(env));
            }
            Ok(result)
        }
    }
}
