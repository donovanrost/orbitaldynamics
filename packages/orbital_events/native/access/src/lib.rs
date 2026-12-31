use orbital_events_access::*;
use orbital_orientation_wire as wire;
use rustler::{Binary, Encoder, Env, NewBinary, Term};

type Packed<'a> = (Binary<'a>, Binary<'a>, Binary<'a>, Binary<'a>, Binary<'a>);
type ModelInput<'a> = (bool, u8, bool, Option<Packed<'a>>, Option<f64>);
type Vector = (f64, f64, f64);
type Location = (Vector, Vector, f64);
fn site((up, origin, mask): Location) -> Option<Site> {
    Site::fixed(origin.into(), up.into(), mask).ok()
}
fn earth((_, _, reject, p, _): ModelInput<'_>) -> Option<Earth<'_>> {
    let (header, cip, days, fixed, leaps) = p?;
    Some(Earth {
        table: wire::table(header.as_slice(), cip.as_slice(), days.as_slice())?,
        fixed: wire::fixed(&fixed)?.map(|eop| Fixed::civil(eop, Rates::default())),
        leaps: wire::leaps(leaps.as_slice())?,
        predicted: if reject {
            Predicted::Reject
        } else {
            Predicted::Accept
        },
    })
}

fn orientation<'a>(model: ModelInput<'_>, earth: Option<&'a Earth<'a>>) -> Option<Orientation<'a>> {
    if model.3.is_some() {
        Some(Orientation::Eop {
            earth: earth?,
            scale: wire::scale_with_tdb(model.1)?,
        })
    } else {
        Some(Orientation::ConstantRotation {
            rate_rad_s: model.4?,
            angle_at_zero_rad: 0.,
        })
    }
}

fn number(b: &[u8]) -> f64 {
    f64::from_ne_bytes(b[..8].try_into().unwrap())
}
fn anchors(bytes: Binary) -> Option<Vec<Anchor>> {
    let (rows, tail) = bytes.as_chunks::<64>();
    if !tail.is_empty() || rows.len() > 10_000 {
        return None;
    }
    Some(
        rows.iter()
            .map(|b| Anchor {
                epoch: Instant {
                    sec: i64::from_ne_bytes(b[..8].try_into().unwrap()),
                    fs: i64::from_ne_bytes(b[8..16].try_into().unwrap()),
                },
                position_km: std::array::from_fn(|i| number(&b[16 + 8 * i..])),
                velocity_km_s: std::array::from_fn(|i| number(&b[40 + 8 * i..])),
            })
            .collect(),
    )
}
fn frame(eme: bool) -> Frame {
    if eme {
        Frame::Eme2000
    } else {
        Frame::Gcrf
    }
}
fn crossing(e: Crossing) -> (f64, f64, f64, f64, u8, bool) {
    let direction = match e.direction {
        Direction::Increasing => 0,
        Direction::Decreasing => 1,
        Direction::Touching => 2,
        Direction::Boundary => 3,
    };
    (
        e.time_s,
        e.bracket_s[0],
        e.bracket_s[1],
        e.elevation_deg,
        direction,
        e.exact_sample,
    )
}
#[rustler::nif(schedule = "DirtyCpu")]
fn ground<'a>(
    env: Env<'a>,
    bytes: Binary<'a>,
    model: ModelInput<'a>,
    sites: Vec<Location>,
    (step_s, tolerance_s, max_iterations, max_evaluations, value_tolerance_deg): (
        f64,
        f64,
        usize,
        usize,
        f64,
    ),
) -> Option<Vec<Term<'a>>> {
    if sites.len() > 16 {
        return None;
    }
    let rows = anchors(bytes)?;
    let publication = earth(model);
    let orientation = orientation(model, publication.as_ref())?;
    let anchors = Anchors::new(&rows, frame(model.0), orientation.clock()).ok()?;
    let arc = Access::new(&anchors, orientation).ok()?;
    let mut grid = arc
        .ground_grid(Controls {
            step_s,
            limits: Limits {
                tolerance_s,
                max_iterations,
            },
            max_evaluations,
            value_tolerance_deg,
        })
        .ok()?;
    sites
        .into_iter()
        .map(|s| {
            let r = grid.ground_search(site(s)?).ok()?;
            if !r.issues.is_empty() {
                return None;
            }
            let mut values = NewBinary::new(env, r.samples.len() * 8);
            let (slots, _) = values.as_mut_slice().as_chunks_mut::<8>();
            for (out, (_, e)) in slots.iter_mut().zip(r.samples) {
                *out = e.to_ne_bytes();
            }
            let windows: Vec<_> = r
                .windows
                .into_iter()
                .map(|w| (w.start.time_s, w.end.time_s))
                .collect();
            let events: Vec<_> = r.events.into_iter().map(crossing).collect();
            Some((r.evaluations, windows, events, Binary::from(values)).encode(env))
        })
        .collect()
}
type RootOutput = (
    f64,
    f64,
    (f64, f64),
    (f64, f64),
    (f64, f64),
    Option<f64>,
    (usize, usize),
);
fn root(r: Root) -> RootOutput {
    (
        r.time_s,
        r.fraction,
        r.bracket_s.into(),
        r.bracket_fractions.into(),
        r.margins_deg.into(),
        r.estimate_margin_deg,
        (r.iterations, r.evaluations),
    )
}
#[rustler::nif(schedule = "DirtyCpu")]
fn sampled<'a>(
    env: Env<'a>,
    bytes: Binary<'a>,
    model: ModelInput<'a>,
    location: Location,
    (mode, tolerance_s, max_iterations): (u8, f64, usize),
) -> Option<Term<'a>> {
    let rows = anchors(bytes)?;
    let publication = earth(model);
    let orientation = orientation(model, publication.as_ref())?;
    let anchors = Anchors::new(&rows, frame(model.0), orientation.clock()).ok()?;
    let arc = Access::new(&anchors, orientation).ok()?;
    let limits = Limits {
        tolerance_s,
        max_iterations,
    };
    let mode = match mode {
        0 => Refinement::Linear,
        1 => Refinement::Chandrupatla(limits),
        2 => Refinement::Bisection(limits),
        _ => return None,
    };
    let r = arc.sample_windows(site(location)?, mode).ok()?;
    let runs: Vec<_> = r
        .runs
        .into_iter()
        .map(|w| (w.first, w.last, w.rise.map(root), w.set.map(root)))
        .collect();
    Some((r.elevations_deg, runs).encode(env))
}
rustler::init!("Elixir.Orbital.Events.Access.Native");
