use orbital_campaign_feasibility::{
    evaluate, Candidate, Capacity, ChargeTrace, Downlink, Error, Metric, Position,
};
use rustler::{Encoder, NifResult, Term};

rustler::atoms! { dirty, domain, overflow, nil }

// Count actual cells before decoding the rest of a potentially large list.
const MAX_CANDIDATES: usize = 64;
const MAX_PAIRS: usize = 512;

#[rustler::nif]
fn small(input: Term) -> NifResult<Term> {
    run(input, true)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn large(input: Term) -> NifResult<Term> {
    run(input, false)
}

// Integers here are exact binary64 inputs. The caller handles wider values.
fn number(term: Term) -> NifResult<f64> {
    if term.is_float() {
        term.decode()
    } else {
        Ok(term.decode::<i64>()? as f64)
    }
}

type Charge<'a> = (Term<'a>, Term<'a>, Term<'a>, Term<'a>);
type Link<'a> = (bool, Term<'a>, Term<'a>, bool, Term<'a>);

fn run(mut input: Term, bounded: bool) -> NifResult<Term> {
    let env = input.get_env();
    let mut samples = Vec::new();
    let mut terms = Vec::new();
    let mut rows = Vec::new();
    while !input.is_empty_list() {
        if bounded && rows.len() >= MAX_CANDIDATES {
            return Ok(dirty().encode(env));
        }
        let (head, tail) = input.list_get_cell()?;
        input = tail;
        let (charge, link): (Option<Charge>, Option<Link>) = head.decode()?;
        let charge = if let Some((initial, mut pairs, last, t)) = charge {
            let start = samples.len();
            while !pairs.is_empty_list() {
                if bounded && samples.len() >= MAX_PAIRS {
                    return Ok(dirty().encode(env));
                }
                let (pair, rest) = pairs.list_get_cell()?;
                pairs = rest;
                let (a, b): (Term, Term) = pair.decode()?;
                terms.push((a, b));
                samples.push((number(a)?, number(b)?));
            }
            Some((
                initial,
                start..samples.len(),
                last,
                number(t)?,
                number(initial)?,
                number(last)?,
            ))
        } else {
            None
        };
        let downlink = if let Some((bits, s, q, completion, t)) = link {
            Some(Downlink {
                capacity: if bits {
                    Capacity::SupportedBits(number(s)?)
                } else {
                    Capacity::SupportedVolumeMb(number(s)?)
                },
                required_volume_mb: number(q)?,
                metric: if completion {
                    Metric::CompletionFraction
                } else {
                    Metric::ShortfallMb
                },
                threshold: number(t)?,
            })
        } else {
            None
        };
        rows.push((charge, link, downlink));
    }
    let candidates = rows.iter().map(|(charge, _, downlink)| Candidate {
        charge: charge.as_ref().map(|(_, range, _, t, initial, last)| {
            (
                ChargeTrace {
                    initial: *initial,
                    rows: &samples[range.clone()],
                    final_soc: *last,
                },
                *t,
            )
        }),
        downlink: *downlink,
    });
    let mut output = Vec::with_capacity(rows.len());
    for (result, (charge, link, _)) in evaluate(candidates).zip(&rows) {
        let battery = match (result.charge, charge) {
            (None, _) => nil().encode(env),
            (Some(Err(Error::ThresholdOutOfDomain)), _) => domain().encode(env),
            (Some(Ok(c)), Some((initial, range, last, ..))) => {
                let actual = match c.limiting {
                    Position::Initial => *initial,
                    Position::Final => *last,
                    Position::Before(i) => terms[range.start + i].0,
                    Position::After(i) => terms[range.start + i].1,
                };
                (actual, c.minimum_soc.passed).encode(env)
            }
            _ => return Err(rustler::Error::BadArg),
        };
        let service = match (result.downlink, link) {
            (None, _) => nil().encode(env),
            (Some(Err(Error::ThresholdOutOfDomain)), _) => domain().encode(env),
            (Some(Err(Error::Overflow)), _) => overflow().encode(env),
            (Some(Ok(d)), Some((bits, s, q, completion, _))) => {
                let supported = if *bits {
                    d.supported_volume_mb.encode(env)
                } else {
                    *s
                };
                // VM max(integer_difference, 0.0) retains the first term on equality.
                let actual =
                    if !completion && supported.is_integer() && q.is_integer() && *q >= supported {
                        (d.check.actual as i64).encode(env)
                    } else {
                        d.check.actual.encode(env)
                    };
                (supported, actual, d.check.passed).encode(env)
            }
            _ => return Err(rustler::Error::BadArg),
        };
        output.push((battery, service));
    }
    Ok(output.encode(env))
}

rustler::init!("Elixir.Orbital.Campaign.Planner.HardFeasibility.Native");
