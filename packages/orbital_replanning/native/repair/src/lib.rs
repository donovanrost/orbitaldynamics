mod replacement;

use orbital_replanning_repair::{
    terms, Activity, Error, Number, Pressure, RepairAction, Weights, PRESSURES,
};
use rustler::{Atom, Decoder, Encoder, Env, Error::BadArg, NifResult, Term};

rustler::atoms! {overflow, moved, replaced, canceled, suppressed, unaffected}

struct Value(Number);
impl<'a> Decoder<'a> for Value {
    fn decode(term: Term<'a>) -> NifResult<Self> {
        Ok(Self(if term.is_float() {
            Number::Float(term.decode()?)
        } else {
            Number::Integer(term.decode()?)
        }))
    }
}
impl Encoder for Value {
    fn encode<'a>(&self, env: Env<'a>) -> Term<'a> {
        match self.0 {
            Number::Integer(n) => n.encode(env),
            Number::Float(n) => n.encode(env),
        }
    }
}

#[rustler::nif]
fn pressure_keys() -> Vec<&'static str> {
    Pressure::ALL.iter().map(|kind| kind.name()).collect()
}

#[rustler::nif]
fn small(row: Term) -> NifResult<Term> {
    run(row, 256)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn large(row: Term) -> NifResult<Term> {
    run(row, usize::MAX)
}

type Input<'a> = (Term<'a>, Term<'a>, Term<'a>, Value, Value);

fn run(row: Term, limit: usize) -> NifResult<Term> {
    let env = row.get_env();
    let ((mut scores, mut tags, mut seconds, churn, movement), mut counts, risk): (
        Input,
        Term,
        Value,
    ) = row.decode()?;
    let mut activities = Vec::new();
    while !scores.is_empty_list() {
        if activities.len() >= limit {
            return Err(BadArg);
        }
        let (score, tail) = scores.list_get_cell()?;
        let (duration, rest) = seconds.list_get_cell()?;
        activities.push(Activity {
            score: score.decode::<Value>()?.0,
            schedule_churn_s: duration.decode::<Value>()?.0,
        });
        scores = tail;
        seconds = rest;
    }
    if !seconds.is_empty_list() {
        return Err(BadArg);
    }
    let mut actions = Vec::new();
    while !tags.is_empty_list() {
        if activities.len() + actions.len() >= limit {
            return Err(BadArg);
        }
        let (tag, tail) = tags.list_get_cell()?;
        let atom: Atom = tag.decode()?;
        actions.push(if atom == moved() {
            RepairAction::Moved
        } else if atom == replaced() {
            RepairAction::Replaced
        } else if atom == canceled() {
            RepairAction::Canceled
        } else if atom == suppressed() {
            RepairAction::Suppressed
        } else if atom == unaffected() {
            RepairAction::Unaffected
        } else {
            return Err(BadArg);
        });
        tags = tail;
    }

    let mut pressures = [0; PRESSURES];
    for count in &mut pressures {
        let (head, tail) = counts.list_get_cell()?;
        *count = head.decode()?;
        counts = tail;
    }
    if !counts.is_empty_list() {
        return Err(BadArg);
    }
    let weights = Weights {
        churn: churn.0,
        movement_per_second: movement.0,
        risk: risk.0,
    };
    match terms(&activities, &actions, pressures, weights) {
        Err(Error::Overflow) => Ok(overflow().encode(env)),
        Err(Error::NonFinite) => Err(BadArg),
        Ok(t) => {
            let penalties: Vec<_> = t.penalties.into_iter().map(|v| v.map(Value)).collect();
            Ok((
                Value(t.score),
                Value(t.activity_score),
                Value(t.schedule_churn_penalty),
                Value(t.schedule_move_penalty),
                penalties,
            )
                .encode(env))
        }
    }
}

rustler::init!("Elixir.Orbital.Replanning.RepairNative");
