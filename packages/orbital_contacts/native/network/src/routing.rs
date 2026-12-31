use super::*;
use network::{Metric, Options, Snapshot};
type Output<'a> = (Binary<'a>, Vec<usize>);
#[rustler::nif(schedule = "DirtyCpu")]
fn snapshots<'a>(
    env: Env<'a>,
    plan: ResourceArc<Plan>,
    epochs: Binary,
    sinks: Vec<usize>,
    sources: Vec<usize>,
    options: (bool, f64, bool),
) -> NifResult<Output<'a>> {
    let (widest, processing, path) = options;

    let count = epochs.len() / 8;
    if count == 0 || epochs.len() != count * 8 || (path && (count != 1 || sources.len() != 1)) {
        return Err(Error::BadArg);
    }
    let size = count
        .checked_mul(sources.len())
        .and_then(|k| k.checked_mul(32))
        .ok_or(Error::BadArg)?;
    let mut out = OwnedBinary::new(size).ok_or(Error::BadArg)?;

    let options = Options {
        metric: if widest {
            Metric::Widest
        } else {
            Metric::Latency
        },
        processing_s: processing,
    };
    let mut write = |index: usize, row: Snapshot| {
        let dst = &mut out[index * 32..index * 32 + 32];
        let floor = row.bottleneck_bps.unwrap_or(0.);
        let (latency, fields) = match row.route {
            None => (-1., [0; 4]),
            Some(r) => (
                r.latency_s,
                [
                    r.next_hop.unwrap_or(r.sink),
                    r.hops,
                    r.sink,
                    r.link.unwrap_or(0),
                ],
            ),
        };
        dst[..8].copy_from_slice(&latency.to_ne_bytes());
        dst[8..16].copy_from_slice(&floor.to_ne_bytes());
        for (buf, v) in dst[16..].chunks_exact_mut(4).zip(fields) {
            buf.copy_from_slice(&(v as u32).to_ne_bytes());
        }
    };
    let route = if path {
        let result = plan
            .0
            .path(value(&epochs, 0), sources[0], &sinks, options)
            .map_err(bad_arg)?;
        write(0, result.snapshot);
        result.links
    } else {
        let times: Vec<_> = (0..count).map(|i| value(&epochs, i)).collect();
        plan.0
            .snapshots(&times, &sinks, &sources, options, write)
            .map_err(bad_arg)?;
        vec![]
    };
    Ok((out.release(env), route))
}
