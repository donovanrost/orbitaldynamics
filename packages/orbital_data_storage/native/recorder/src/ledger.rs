//! Positional transport for interned asset, source and contact indices.
use orbital_data_storage_ledger::{self as fifo, ActiveOrder, Activity, Asset, Kind, Number, Row};
use rustler::{Decoder, Encoder, Env, Error, NifResult, Term};

#[derive(Clone, Copy)]
struct Value(Number);
impl<'a> Decoder<'a> for Value {
    fn decode(t: Term<'a>) -> NifResult<Self> {
        if t.is_integer() {
            Ok(Self(Number::Integer(t.decode()?)))
        } else {
            Ok(Self(Number::Float(t.decode()?)))
        }
    }
}
impl Encoder for Value {
    fn encode<'a>(&self, env: Env<'a>) -> Term<'a> {
        match self.0 {
            Number::Integer(x) | Number::Limbs64(x) => x.encode(env),
            Number::Float(x) => x.encode(env),
        }
    }
}

type InputRow = (Value, Value, Value, u8, usize, Value);
type Input = (
    (Value, Value, Value, Option<Value>, Option<Value>),
    Vec<(Value, Option<Value>)>,
    usize,
    Vec<InputRow>,
    Option<(usize, Vec<usize>)>,
);
fn asset(
    ((start, stop, capacity, write, read), lots, contacts, rows, order): Input,
    limb: bool,
) -> Asset {
    let convert = |v: Value| match v.0 {
        Number::Integer(x) if limb => Number::Limbs64(x),
        value => value,
    };
    let rows = rows
        .into_iter()
        .map(|(a, b, amount, tag, id, cap)| {
            let activity = match tag {
                0 => Activity::Offer {
                    contact: id,
                    playback_cap: convert(cap),
                },
                _ => Activity::Generate {
                    source: id,
                    kind: match tag {
                        1 => Kind::Product,
                        2 => Kind::Continuous,
                        _ => Kind::Invalid,
                    },
                },
            };
            Row {
                start: convert(a),
                end: convert(b),
                amount: convert(amount),
                activity,
            }
        })
        .collect();
    Asset {
        start: convert(start),
        stop: convert(stop),
        capacity: convert(capacity),
        max_write: write.map(convert),
        max_read: read.map(convert),
        initial: lots
            .into_iter()
            .map(|(v, t)| (convert(v), t.map(convert)))
            .collect(),
        contacts,
        rows,
        order: order.map(|(threshold, ranks)| ActiveOrder { threshold, ranks }),
    }
}

fn latency(l: Option<fifo::Latency>) -> Option<(Value, Value, Value, Value, Value, Value, Value)> {
    l.map(|x| {
        (
            Value(x.known_bit),
            Value(x.min_s),
            Value(x.max_s),
            Value(x.mean_s),
            Value(x.p50_s),
            Value(x.p90_s),
            Value(x.p99_s),
        )
    })
}

fn report(env: Env<'_>, r: fifo::Report) -> Term<'_> {
    let t = r.totals;
    let totals = (
        Value(t.initial),
        Value(t.generated),
        Value(t.rejected),
        Value(t.overflow),
        Value(t.delivered),
        Value(t.backlog),
    );
    let sources = r
        .sources
        .into_iter()
        .map(|(id, s)| {
            let reason = match s.incomplete {
                None => 0,
                Some(fifo::Incomplete::Lost) => 1,
                Some(fifo::Incomplete::Backlog) => 2,
            };
            let contacts = s
                .by_contact
                .into_iter()
                .map(|(i, m)| (i, Value(m)))
                .collect::<Vec<_>>();
            (
                id,
                s.kind == Kind::Continuous,
                (
                    Value(s.end),
                    Value(s.generated),
                    Value(s.rejected),
                    Value(s.overflow),
                    Value(s.delivered),
                    Value(s.backlog),
                ),
                contacts,
                (
                    s.last_delivery.map(Value),
                    reason,
                    s.completion.map(Value),
                    s.product_latency.map(Value),
                ),
            )
        })
        .collect::<Vec<_>>();
    let contacts = r
        .contacts
        .into_iter()
        .map(|(id, c)| {
            let by_source = c
                .by_source
                .into_iter()
                .map(|(i, m)| (i, Value(m)))
                .collect::<Vec<_>>();
            (
                id,
                Value(c.offered),
                Value(c.delivered),
                Value(c.empty),
                Value(c.limited),
                by_source,
            )
        })
        .collect::<Vec<_>>();
    let history = r
        .history
        .into_iter()
        .map(|(t, v)| (Value(t), Value(v)))
        .collect::<Vec<_>>();
    (
        totals,
        sources,
        contacts,
        history,
        (
            Value(r.peak),
            Value(r.peak_at),
            Value(r.min_margin),
            r.oldest_age.map(Value),
        ),
        (Value(r.censored), Value(r.censored_age_bit_s)),
        latency(r.latency),
    )
        .encode(env)
}

rustler::atoms! {error,invalid_input,integer_overflow,overlap,invalid_source,conflicting_source,delivery,capacity_mismatch,empty_mismatch}

fn failure(env: Env<'_>, index: usize, e: fifo::Error) -> NifResult<Term<'_>> {
    use fifo::Error::*;
    let code = match e {
        Arithmetic => return Err(Error::RaiseAtom("badarith")),
        IntegerOverflow => integer_overflow(),
        InvalidInput => invalid_input(),
        OverlappingOffers => overlap(),
        InvalidSource => invalid_source(),
        ConflictingSource => conflicting_source(),
        DeliveryExceedsInventory => delivery(),
        CapacityMismatch => capacity_mismatch(),
        EmptyMismatch => empty_mismatch(),
    };
    Ok((error(), index, code).encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn ledger(env: Env<'_>, inputs: Vec<Input>, prefix: bool, probe: f64) -> NifResult<Term<'_>> {
    let edge = (1_i128 << 116) + (1_i128 << 63) + 1;
    let limb = if probe == Number::Limbs64(edge).real() {
        true
    } else if probe == Number::Integer(edge).real() {
        false
    } else {
        return Err(Error::BadArg);
    };
    let assets = inputs
        .into_iter()
        .map(|input| asset(input, limb))
        .collect::<Vec<_>>();
    if prefix {
        for (i, a) in assets.iter().enumerate() {
            if let Err(e) = fifo::replay(a) {
                return failure(env, i, e);
            }
        }
        return Ok(().encode(env));
    }
    match fifo::budget(&assets) {
        Err((index, e)) => failure(env, index, e),
        Ok(fleet) => {
            let reports = fleet
                .reports
                .into_iter()
                .map(|r| report(env, r))
                .collect::<Vec<_>>();
            Ok((reports, latency(fleet.latency)).encode(env))
        }
    }
}
