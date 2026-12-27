mod channel;
mod detector;
mod gamma;
mod pointing;
mod prepared;
mod uplink;
mod windows;
use detector::{interpolate, Table};
use pointing::{db, Pattern, Pointing};
use rustler::{Binary, Env, Error, NifMap, NifResult, OwnedBinary, ResourceArc};
use std::f64::consts::PI;
use windows::{Level, Row, Window};

#[derive(NifMap)]
struct Mode {
    rate: f64,
    cap: Option<f64>,
    table: Table,
}
#[derive(NifMap)]
struct Config {
    channel: Option<channel::Input>,
    beam: (f64, f64, f64, f64),
    sigma: f64,
    bias: f64,
    compensation: (f64, f64),
    policy: f64,
    reserve: f64,
    constant: f64,
    bodies: Vec<(f64, f64)>,
    fov: f64,
    modes: Vec<Mode>,
    link: f64,
}
struct Model {
    channel: Option<channel::Channel>,
    point: Pointing,
    config: Config,
    peak: f64,
}
#[rustler::resource_impl]
impl rustler::Resource for Model {}

#[rustler::nif(schedule = "DirtyCpu")]
fn prepare(config: Config) -> NifResult<(ResourceArc<Model>, f64, f64)> {
    let mut config = config;
    if !(1..=16).contains(&config.modes.len())
        || config.bodies.len() > 3
        || config.modes.iter().any(|m| {
            m.table.is_empty()
                || m.table.windows(2).any(|w| w[0].0 >= w[1].0)
                || m.table.iter().any(|v| v.1 <= 0.)
        })
    {
        return Err(Error::BadArg);
    }
    let beam = Pattern::new(config.beam).ok_or(Error::BadArg)?;
    let gain = beam.gain;
    let divergence = beam.divergence;
    let channel = config
        .channel
        .take()
        .map(|input| input.prepare(&beam, config.sigma, config.policy))
        .transpose()?;
    let split = channel.as_ref().is_some_and(|ch| ch.random);
    let policy = if split {
        config.policy / 2.
    } else {
        config.policy
    };
    // With centered tracking throughout the correction table the
    // Rayleigh quantile is analytic. Skip the biased Rice table.
    let centered = config.bias == 0.
        && config.compensation.1 == 1.
        && config.compensation.0 >= uplink::MAX_PAA
        && channel.as_ref().is_some_and(|ch| ch.corrected());
    let point = Pointing {
        tables: prepared::Tables::new(
            &beam,
            config.sigma,
            if centered { 0. } else { policy },
            channel.as_ref().is_some_and(|ch| ch.wander()),
        ),
        survival: pointing::Survival::new(config.bias, config.sigma, config.compensation.1 == 1.),
        beam,
        sigma: config.sigma,
        bias: config.bias,
        policy,
        compensation: config.compensation,
    };
    let peak = config.link * gain;
    Ok((
        ResourceArc::new(Model {
            channel,
            point,
            config,
            peak,
        }),
        gain,
        divergence,
    ))
}

fn overlap(f: f64, r: f64, d: f64) -> f64 {
    if r == 0. {
        return (d <= f) as u8 as f64;
    }
    if d >= f + r {
        return 0.;
    }
    if d <= (r - f).abs() {
        return (r / f).powi(2).min(1.);
    }
    let x = (d * d + f * f - r * r) / (2. * d);
    let sector = |a: f64, z: f64| a * a * (z / a).clamp(-1., 1.).acos();
    ((sector(f, x) + sector(r, d - x) - d * (f * f - x * x).max(0.).sqrt()) / (PI * f * f))
        .clamp(0., 1.)
}
fn read(buf: &[u8], i: usize) -> f64 {
    f64::from_ne_bytes(buf[i * 8..i * 8 + 8].try_into().unwrap())
}
type Results<'a> = (Vec<Binary<'a>>, Vec<Window>, Vec<(f64, f64, f64)>);
#[rustler::nif(schedule = "DirtyCpu")]
fn evaluate<'a>(
    env: Env<'a>,
    model: ResourceArc<Model>,
    cols: Vec<Binary<'a>>,
    windows: Vec<(f64, f64)>,
    ids: Vec<usize>,
    schedule: Option<Vec<(f64, f64, f64)>>,
) -> NifResult<Results<'a>> {
    if model.channel.is_some() {
        run::<true>(env, &model, cols, windows, ids, schedule)
    } else {
        run::<false>(env, &model, cols, windows, ids, schedule)
    }
}

// Specialize once per scan so vacuum rows have no channel bookkeeping.
fn run<'a, const GROUND: bool>(
    env: Env<'a>,
    model: &Model,
    cols: Vec<Binary<'a>>,
    windows: Vec<(f64, f64)>,
    ids: Vec<usize>,
    schedule: Option<Vec<(f64, f64, f64)>>,
) -> NifResult<Results<'a>> {
    let c = &model.config;
    let extra = model
        .channel
        .as_ref()
        .map_or(0, |ch| 1 + usize::from(ch.background.is_some()));
    let limit = if GROUND { 13 + channel::COLUMNS } else { 13 };
    if cols.len() != 3 + c.bodies.len() + extra
        || ids.len() > limit
        || ids.iter().any(|&i| i >= limit)
    {
        return Err(Error::BadArg);
    }
    let len = cols[0].len();
    if len == 0 || !len.is_multiple_of(8) || cols.iter().any(|b| b.len() != len) {
        return Err(Error::BadArg);
    }
    let n = len / 8;
    let mut outputs = ids
        .iter()
        .map(|_| OwnedBinary::new(len).ok_or(Error::BadArg))
        .collect::<NifResult<Vec<_>>>()?;
    // Borrow each binary once. The full vacuum manifest is already in
    // result order, so no column lookup is needed on that path.
    let mut buffers: Vec<_> = outputs
        .iter_mut()
        .map(|b| b.as_chunks_mut::<8>().0)
        .collect();
    let ordered = !GROUND && ids.iter().copied().eq(0..13);
    let mut summaries: Vec<Window> = windows.iter().map(|_| Window::default()).collect();
    let mut details = vec![];
    let mut w = 0;
    let mut row = Row {
        time: 0.,
        levels: vec![Level::default(); c.modes.len()],
    };
    let mut last = Row {
        time: 0.,
        levels: row.levels.clone(),
    };
    let mut previous = f64::NEG_INFINITY;
    let mut cached = None;
    let mut loss_db = [0.; 3];
    let diagnostics = (ids.contains(&6), ids.contains(&7));
    for i in 0..n {
        let t = read(&cols[0], i);
        let km = read(&cols[1], i);
        let paa = read(&cols[2], i);
        if !t.is_finite()
            || t <= previous
            || !(1e-9..=1e15).contains(&km)
            || !(0.0..=0.1).contains(&paa)
        {
            return Err(Error::BadArg);
        }
        let mut background = c.constant;
        for (j, &(radius, power)) in c.bodies.iter().enumerate() {
            let d = read(&cols[3 + j], i);
            if d == -1e300 && radius == 0. {
                continue;
            }
            if !(0.0..=PI).contains(&d) {
                return Err(Error::BadArg);
            }
            background += power * overlap(c.fov, radius, d);
        }
        let before = previous;
        previous = t;
        if ids.is_empty()
            && n > 1
            && (w == windows.len() || (i + 1 < n && read(&cols[0], i + 1) < windows[w].0))
        {
            continue;
        }
        let mut ground = if GROUND {
            let ch = model.channel.as_ref().unwrap();
            let j = 3 + c.bodies.len();
            if let Some(max) = ch.background {
                let power = read(&cols[j + 1], i);
                if !(0.0..=max).contains(&power) {
                    return Err(Error::BadArg);
                }
                background += power;
            }
            let el = read(&cols[j], i);
            // Only extend a bracket for interpolation at an in-domain edge.
            // Otherwise a low mask could create service entirely below the table.
            let bracket = if el < channel::MIN && w < windows.len() {
                let at = |other: usize, edge: f64| {
                    let fraction = (edge - t) / (read(&cols[0], other) - t);
                    fraction <= 1. && el + (read(&cols[j], other) - el) * fraction >= channel::MIN
                };
                (t < windows[w].0 && i + 1 < n && at(i + 1, windows[w].0))
                    || (t > windows[w].1 && i > 0 && at(i - 1, windows[w].1))
            } else {
                false
            };
            ch.sample(&model.point, el, paa, bracket)?
        } else {
            None
        };
        let key = if c.compensation.1 == 1. && paa <= c.compensation.0 {
            0.
        } else {
            paa
        };
        let loss = if let Some(g) = &ground {
            g.loss
        } else {
            match cached {
                Some((k, v)) if k == key => v,
                _ => {
                    let v = model.point.loss(paa, diagnostics);
                    if !ids.is_empty() {
                        loss_db = [-db(v.fixed), -db(v.mean), -db(v.allocated)];
                    }
                    cached = Some((key, v));
                    v
                }
            }
        };
        let channel = if GROUND {
            ground
                .as_ref()
                .map_or(0., |g| g.factors[..4].iter().product())
        } else {
            1.
        };
        let on_axis = model.peak * channel / (km * km);
        let received = on_axis * loss.allocated * ground.as_ref().map_or(1., |g| g.factors[4]);
        let mut selected = 0;
        let mut required = 0.;
        let mut saturated = 0u32;
        row.time = t;
        for (j, mode) in c.modes.iter().enumerate() {
            let (threshold, margin, outage) = if mode.cap.is_some_and(|cap| background > cap) {
                saturated |= 1 << j;
                (-1., -300. - c.reserve, 1.)
            } else {
                let threshold = interpolate(&mode.table, background);
                (
                    threshold,
                    db(received / threshold) - c.reserve,
                    if let Some(g) = &mut ground {
                        g.outage(&model.point, threshold / on_axis)
                    } else {
                        model.point.outage(loss, threshold / on_axis)
                    },
                )
            };
            row.levels[j] = Level { margin, outage };
            if j == 0 || margin >= 0. {
                selected = j;
                required = threshold
            }
            if n == 1 {
                details.push((threshold, margin, outage))
            }
        }
        if !ids.is_empty() {
            let level = row.levels[selected];
            let rate = if level.margin >= 0. {
                c.modes[selected].rate
            } else {
                0.
            };
            // Tracked vacuum rows often share one pointing distribution for the entire pass.
            if GROUND {
                loss_db = [-db(loss.fixed), -db(loss.mean), -db(loss.allocated)];
            }
            let data = [
                received,
                background,
                required,
                level.margin,
                selected as f64,
                rate,
                loss_db[0],
                loss_db[1],
                loss.residual,
                level.outage,
                on_axis,
                loss_db[2],
                saturated as f64,
            ];
            if ordered {
                for (buf, x) in buffers.iter_mut().zip(data) {
                    buf[i] = x.to_ne_bytes()
                }
            } else {
                let extra = ground.as_ref().map_or([-1e300; channel::COLUMNS], |g| {
                    g.diagnostics(model.point.beam.divergence, km)
                });
                for (buf, &j) in buffers.iter_mut().zip(&ids) {
                    buf[i] = if !GROUND || j < 13 {
                        data[j]
                    } else {
                        extra[j - 13]
                    }
                    .to_ne_bytes();
                }
            }
        }
        if i > 0 {
            while w < windows.len() && windows[w].0 < t {
                let (s, e) = windows[w];
                let a = s.max(before);
                let b = e.min(t);
                if a < b {
                    let window = &mut summaries[w];
                    let deterministic =
                        c.sigma == 0. && model.channel.as_ref().is_none_or(|ch| !ch.random);
                    let mut integrate = |l, r, prob| {
                        window.integrate(&last, &row, (l, r), &c.modes, deterministic, prob)
                    };
                    if let Some(rows) = &schedule {
                        let mut start = a;
                        for &(l, r, p) in &rows[rows.partition_point(|x| x.1 <= a)..] {
                            if l >= b {
                                break;
                            }
                            if l > start {
                                integrate(start, l, 0.)
                            }
                            integrate(l.max(a), r.min(b), p);
                            start = r;
                            if r >= b {
                                break;
                            }
                        }
                        if start < b {
                            integrate(start, b, 0.)
                        }
                    } else {
                        integrate(a, b, 1.)
                    }
                }
                if e > t {
                    break;
                }
                w += 1;
            }
        }
        if (saturated != 0 || GROUND) && w < windows.len() && windows[w].0 <= t && t < windows[w].1
        {
            summaries[w].saturated_samples += usize::from(saturated != 0);
            if let Some(g) = ground {
                summaries[w].weak_limit_samples += usize::from(g.weak_limit);
                if g.uplink {
                    summaries[w].near_field_samples += usize::from(g.near_field(km));
                    match g.beam.regime() {
                        0 => summaries[w].vacuum_samples += 1,
                        1 => summaries[w].core_samples += 1,
                        2 => summaries[w].mixed_samples += 1,
                        _ => summaries[w].halo_samples += 1,
                    }
                }
            } else if GROUND {
                summaries[w].domain_limit_samples += 1;
            }
        }
        std::mem::swap(&mut last, &mut row);
    }
    Ok((
        outputs.into_iter().map(|b| b.release(env)).collect(),
        summaries,
        details,
    ))
}
rustler::init!("Elixir.Orbital.Link.Optical.Native");
