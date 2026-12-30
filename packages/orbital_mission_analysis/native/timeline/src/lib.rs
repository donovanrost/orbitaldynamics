use orbital_mission_analysis_timeline::{replay, Contact, Delivery, Limits, Span, State};
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};

type Config = (f64, f64, f64, f64);
type Initial = (f64, f64, f64, f64, f64, f64, Option<(f64, f64)>);
const INPUT: usize = 6 * 8;
const CONTACT: usize = 3 * 8;
const OUTPUT: usize = 23 * 8;

#[rustler::nif]
fn batch<'a>(
    env: Env<'a>,
    config: Config,
    initial: Initial,
    spans: Binary<'a>,
    contacts: Binary<'a>,
) -> NifResult<Binary<'a>> {
    if spans.len() > 128 * INPUT || contacts.len() > 128 * CONTACT {
        return Err(Error::BadArg);
    }
    apply(env, config, initial, spans, contacts)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn batch_dirty<'a>(
    env: Env<'a>,
    config: Config,
    initial: Initial,
    spans: Binary<'a>,
    contacts: Binary<'a>,
) -> NifResult<Binary<'a>> {
    apply(env, config, initial, spans, contacts)
}

fn apply<'a>(
    env: Env<'a>,
    (capacity, reserve, write, read): Config,
    (stored, generated, written, downlinked, lost, unused, delivery): Initial,
    spans: Binary<'a>,
    contacts: Binary<'a>,
) -> NifResult<Binary<'a>> {
    let (inputs, rest) = spans.as_slice().as_chunks::<INPUT>();
    let (edges, tail) = contacts.as_slice().as_chunks::<CONTACT>();
    if !rest.is_empty() || !tail.is_empty() || inputs.len() > 512 || edges.len() > 512 {
        return Err(Error::BadArg);
    }
    let spans: Vec<_> = inputs
        .iter()
        .map(|bytes| {
            let [start, end, generation, phase_rate, tx_cap, required] = bytes
                .as_chunks::<8>()
                .0
                .try_into()
                .map(|a: [[u8; 8]; 6]| a.map(f64::from_ne_bytes))
                .unwrap();
            Span {
                start,
                end,
                generation: Some(generation),
                phase_rate,
                tx_cap: Some(tx_cap),
                required: Some(required),
            }
        })
        .collect();
    let contacts: Vec<_> = edges
        .iter()
        .map(|bytes| {
            let [start, end, offer] = bytes
                .as_chunks::<8>()
                .0
                .try_into()
                .map(|a: [[u8; 8]; 3]| a.map(f64::from_ne_bytes))
                .unwrap();
            Contact { start, end, offer }
        })
        .collect();
    let state = State {
        stored,
        generated,
        written,
        downlinked,
        lost,
        unused,
        delivery: delivery.map(|(delivered, preempted)| Delivery {
            delivered,
            preempted,
        }),
    };
    let result = replay(
        Limits {
            capacity,
            reserve,
            write,
            read,
        },
        state,
        &spans,
        &contacts,
    )
    .map_err(|_| Error::BadArg)?;
    if result.rows.len() != inputs.len() {
        return Err(Error::BadArg);
    }
    let mut output = OwnedBinary::new(inputs.len() * OUTPUT).ok_or(Error::RaiseAtom("enomem"))?;
    for (row, bytes) in result
        .rows
        .iter()
        .zip(output.as_mut_slice().as_chunks_mut::<OUTPUT>().0)
    {
        let s = row.state;
        let d = s.delivery.unwrap_or_default();
        let (actual, read_margin, delivery_margin) = row.reservation.map_or((0., 0., 0.), |r| {
            (r.actual.delivered, r.read_margin, r.delivery_margin)
        });
        let values = [
            s.stored,
            s.generated,
            s.written,
            s.downlinked,
            s.lost,
            s.unused,
            d.delivered,
            d.preempted,
            row.offer,
            row.downlink_rate,
            row.generated,
            row.written,
            row.downlinked,
            row.overflow,
            row.rejected,
            row.unused,
            actual,
            read_margin,
            delivery_margin,
            row.reserve_margin.unwrap_or_default(),
            row.capacity_margin,
            row.write_margin,
        ];
        bytes[..8].copy_from_slice(&(row.contact.map_or(0, |i| i + 1) as u64).to_ne_bytes());
        for (slot, value) in bytes[8..].as_chunks_mut::<8>().0.iter_mut().zip(values) {
            *slot = value.to_ne_bytes();
        }
    }
    Ok(Binary::from_owned(output, env))
}
rustler::init!("Elixir.Orbital.MissionAnalysis.Resource.Timeline.Native");
