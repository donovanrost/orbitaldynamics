use orbital_campaign_strategy::{
    Activity, ActivityKind, Branch, Error, Number, Objective, Term as Key, Weights, PRESSURES,
};
use rustler::{Binary, Decoder, Encoder, Env, Error::BadArg, NifResult, Term};

rustler::atoms! {overflow}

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
fn term_names() -> Vec<&'static str> {
    Key::ALL.iter().map(|k| k.name()).collect()
}

type ActivityRow<'a> = (
    Value,
    Option<Binary<'a>>,
    Option<Binary<'a>>,
    Option<Value>,
    Option<Value>,
);
type ObjectiveRow = (Value, u64, Option<Value>, Value, bool);
type Adjustments = (bool, Value, Value, Value, Value, Value);
type Six = (Value, Value, Value, Value, Value, Value);
type Row<'a> = (
    Term<'a>,
    Term<'a>,
    Option<f64>,
    Adjustments,
    (u64, Term<'a>, u64),
    (Six, Six),
    f64,
);

#[rustler::nif]
fn small(rows: Term) -> NifResult<Term> {
    run(rows, true)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn large(rows: Term) -> NifResult<Term> {
    run(rows, false)
}

fn run(mut rows: Term, bounded: bool) -> NifResult<Term> {
    let env = rows.get_env();
    let mut out = Vec::new();
    let mut cells = 0;
    let mut bytes = 0;
    while !rows.is_empty_list() {
        if bounded && out.len() >= 8 {
            return Err(BadArg);
        }
        let (row, tail) = rows.list_get_cell()?;
        rows = tail;
        let (
            mut acts,
            mut goals,
            priority_ratio,
            (fuel_mode, fuel, churn, movement, resource, feedback),
            (risk_count, mut counts, approvals),
            (a, b),
            probability,
        ): Row = row.decode()?;
        let mut pressures = [0; PRESSURES];
        for n in &mut pressures {
            let (v, tail) = counts.list_get_cell()?;
            *n = v.decode()?;
            counts = tail;
        }
        if !counts.is_empty_list() {
            return Err(BadArg);
        }
        let mut activities = Vec::new();
        while !acts.is_empty_list() {
            let (head, tail) = acts.list_get_cell()?;
            acts = tail;
            let (score, scenario, target, end, start): ActivityRow = head.decode()?;
            let scenario = scenario.map(|id| id.as_slice());
            let target = target.map(|id| id.as_slice());
            cells += 1;
            bytes += scenario.map_or(0, <[u8]>::len) + target.map_or(0, <[u8]>::len);
            if bounded && (cells > 128 || bytes > 16384) {
                return Err(BadArg);
            }
            let kind = match (end, start) {
                (Some(end), None) => ActivityKind::Observation {
                    target,
                    end_s: end.0,
                },
                (None, Some(start)) if target.is_none() => {
                    ActivityKind::Downlink { start_s: start.0 }
                }
                (None, None) if target.is_none() => ActivityKind::Other,
                _ => return Err(BadArg),
            };
            activities.push(Activity {
                score: score.0,
                scenario,
                kind,
            });
        }
        let mut objectives = Vec::new();
        while !goals.is_empty_list() {
            cells += 1;
            if bounded && cells > 128 {
                return Err(BadArg);
            }
            let (head, tail) = goals.list_get_cell()?;
            goals = tail;
            let (required, planned_contacts, mb, planned, contacts_declared): ObjectiveRow =
                head.decode()?;
            objectives.push(Objective {
                required_contacts: required.0,
                planned_contacts,
                required_mb: mb.map(|v| v.0),
                planned_mb: planned.0,
                contacts_declared,
            });
        }
        let (
            Value(mission_value),
            Value(coverage),
            Value(revisit),
            Value(latency),
            Value(downlink_completion),
            Value(fuel_preservation),
        ) = a;
        let (
            Value(schedule_stability),
            Value(asset_balance),
            Value(priority_commitment),
            Value(risk),
            Value(approval_load),
            Value(probability_weight),
        ) = b;
        let branch = Branch {
            activities: &activities,
            objectives: &objectives,
            priority_ratio,
            fuel_mode,
            fuel_margin: fuel.0,
            churn_penalty: churn.0,
            move_penalty: movement.0,
            resource_adjustment: resource.0,
            feedback_adjustment: feedback.0,
            risk_count,
            pressures,
            approvals,
            probability,
            weights: Weights {
                mission_value,
                coverage,
                revisit,
                latency,
                downlink_completion,
                fuel_preservation,
                schedule_stability,
                asset_balance,
                priority_commitment,
                risk,
                approval_load,
                probability: probability_weight,
            },
        };
        match branch.score() {
            Err(Error::Overflow) => out.push(overflow().encode(env)),
            Err(_) => return Err(BadArg),
            Ok(result) => {
                let c = result.completion;
                let completion = (
                    Value(c.required_contacts),
                    c.planned_contacts,
                    c.required_mb.map(Value),
                    Value(c.planned_mb),
                    c.ratio,
                );
                let terms: Vec<_> = result.named().map(|(_, v)| Value(v)).collect();
                out.push((terms, result.targets, result.revisits, completion).encode(env));
            }
        }
    }
    Ok(out.encode(env))
}

rustler::init!("Elixir.Orbital.Campaign.Planner.StrategicScoreTerms.Native");
