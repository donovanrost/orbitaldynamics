use super::{
    indexed::{encode, site, OUTPUT},
    read,
};
use orbital_reflector_illumination::search::*;
use orbital_trajectory_nif::{decode, Handle};
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};
use SearchError::*;
type Result<T> = std::result::Result<T, SearchError>;
fn status(error: SearchError) -> u8 {
    match error {
        Budget => 1,
        Resolution => 2,
        Iterations => 3,
        InvalidInput | Unavailable(_) | Point(_) => 4,
        Limit => 5,
        Retry => 6,
    }
}
fn put(out: &mut Vec<u8>, n: usize) {
    out.extend((n as u32).to_be_bytes())
}
fn number(out: &mut Vec<u8>, x: f64) {
    out.extend(x.to_be_bytes())
}
fn write_gap(out: &mut Vec<u8>, g: &Gap) {
    number(out, g.lo);
    number(out, g.hi);
    out.push(match g.issue {
        Issue::Merged => 0,
        Issue::Scan => 1,
        Issue::Plateau => 2,
        Issue::Root => 3,
        Issue::Window => 4,
        Issue::Contradiction => 5,
        Issue::Bracket => 6,
        Issue::Strict => 7,
        Issue::Crossing(_) => 8,
    });
    if let Issue::Crossing(values) = g.issue {
        for v in values {
            number(out, v)
        }
    }
    out.push(g.ids.len() as u8);
    out.extend(g.ids.iter().map(|&x| x as u8));
}
fn write_edge(out: &mut Vec<u8>, e: &Edge) {
    number(out, e.time);
    out.extend(e.clips.to_be_bytes());
    out.push(e.roots.len() as u8);
    for (id, r) in &e.roots {
        out.push(*id as u8);
        number(out, r.lo);
        number(out, r.hi);
        number(out, r.t)
    }
    out.push(e.gap.is_some() as u8);
    if let Some(g) = &e.gap {
        write_gap(out, g)
    }
}

fn write_group(out: &mut Vec<u8>, g: Group) {
    out.push(g.unknown as u8);
    for n in [
        g.sources,
        g.functions,
        g.endpoint_sources,
        g.endpoint_functions,
        g.observations,
        g.feasible,
    ]
    .into_iter()
    .chain(g.failures)
    {
        put(out, n)
    }
    number(out, g.scanned_s);
    number(out, g.skipped_s);
    put(out, g.gaps.len());
    for gap in &g.gaps {
        write_gap(out, gap)
    }
    put(out, g.windows.len());
    for result in g.windows {
        match result {
            Err(reason) => out.push(match reason {
                Rejection::Resolution => 1,
                Rejection::Empty => 2,
                Rejection::Duration => 3,
                Rejection::Endpoint => 4,
                Rejection::Interior => 5,
            }),
            Ok(w) => {
                out.push(0);
                put(out, w.count);
                write_edge(out, &w.left);
                write_edge(out, &w.right);
                let start = out.len();
                out.resize(start + 2 * OUTPUT, 0);
                let (entry, exit) = out[start..].split_at_mut(OUTPUT);
                encode(&w.entry, entry);
                encode(&w.exit, exit);
            }
        }
    }
}
fn spans(b: &[u8]) -> Result<Vec<Span>> {
    if !b.len().is_multiple_of(16) || b.len() > 16 * 4096 {
        return Err(Limit);
    }

    let spans: Vec<_> = b
        .as_chunks::<16>()
        .0
        .iter()
        .map(|r| (read(r, 0), read(r, 1)))
        .collect();
    validate_spans(&spans)?;
    Ok(spans)
}
fn pair(batch: &mut Batch, p: &Policy, b: &[u8]) -> Result<Vec<u8>> {
    if b.len() < 188 {
        return Err(InvalidInput);
    }
    let start = read(b, 0);
    let stop = read(b, 1);
    let duration = read(b, 2);
    batch.validate_interval(start, stop, duration)?;
    let split = 188 + 16 * u32::from_be_bytes(b[184..188].try_into().unwrap()) as usize;
    if split > b.len() {
        return Err(InvalidInput);
    }
    let q = Request {
        start,
        stop,
        duration,
        site: &site(b[24..184].try_into().unwrap()),
        inside: &spans(&b[split..])?,
    };

    let mut out = vec![0];
    for g in batch.search(p, &q, &spans(&b[188..split])?)? {
        write_group(&mut out, g)
    }
    Ok(out)
}
#[rustler::nif(schedule = "DirtyCpu")]
fn search<'a>(
    env: Env<'a>,
    src: Handle<'a>,
    controls: Binary<'a>,
    work: Binary<'a>,
) -> NifResult<Binary<'a>> {
    let src = decode(src)?;
    if controls.len() != 17 * 8
        || work.len() > 2_000_000
        || !(0..17).all(|i| read(&controls, i).is_finite())
    {
        return Err(Error::BadArg);
    }
    let p = Policy {
        step: read(&controls, 0),
        tol: read(&controls, 1),
        lookback: read(&controls, 2),
        entry: read(&controls, 3),
        exit: read(&controls, 4),
        iterations: read(&controls, 5) as usize,
        budget: read(&controls, 6) as usize,
        blocks: read(&controls, 7) == 1.,
        near: std::array::from_fn(|i| read(&controls, 8 + i)),
    };
    p.validate().map_err(|_| Error::BadArg)?;
    // Singleton calls may spend a full search budget. Multi-pair calls
    // yield after 4096 observations, returning uncompleted work for retry.
    let single = work.len() >= 4
        && u32::from_be_bytes(work[..4].try_into().unwrap()) as usize == work.len() - 4;
    let mut batch = Batch::new(&src, if single { p.budget } else { 4096 });
    let mut input = &work[..];
    let mut bytes = vec![];
    let mut count = 0;
    while !input.is_empty() {
        count += 1;
        if count > 32 || input.len() < 4 {
            return Err(Error::BadArg);
        }
        let n = u32::from_be_bytes(input[..4].try_into().unwrap()) as usize;
        if n > input.len() - 4 {
            return Err(Error::BadArg);
        }
        let row = pair(&mut batch, &p, &input[4..4 + n]).unwrap_or_else(|code| vec![status(code)]);
        put(&mut bytes, row.len());
        bytes.extend(row);
        input = &input[4 + n..];
    }
    let mut out = OwnedBinary::new(bytes.len()).ok_or(Error::BadArg)?;
    out.copy_from_slice(&bytes);
    Ok(out.release(env))
}

#[test]
fn error_codes() {
    assert_eq!(
        [
            Budget,
            Resolution,
            Iterations,
            InvalidInput,
            Unavailable(orbital_trajectory::ReportError::NumericalRange),
            Point(orbital_reflector_illumination::PointError::Site),
            Limit,
            Retry
        ]
        .map(status),
        [1, 2, 3, 4, 4, 4, 5, 6]
    );
}
