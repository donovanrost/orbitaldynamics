mod detector;
mod pointing;
mod prepared;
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
    point: Pointing,
    config: Config,
    peak: f64,
}
#[rustler::resource_impl]
impl rustler::Resource for Model {}

#[rustler::nif(schedule = "DirtyCpu")]
fn prepare(config: Config) -> NifResult<(ResourceArc<Model>, f64, f64)> {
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
    let point = Pointing {
        tables: prepared::Tables::new(&beam, config.sigma, config.policy),
        survival: pointing::Survival::new(config.bias, config.sigma, config.compensation.1 == 1.),
        beam,
        sigma: config.sigma,
        bias: config.bias,
        policy: config.policy,
        compensation: config.compensation,
    };
    let peak = config.link * gain;
    Ok((
        ResourceArc::new(Model {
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
) -> NifResult<Results<'a>> {
    let c = &model.config;
    if cols.len() != 3 + c.bodies.len() || ids.len() > 13 || ids.iter().any(|&i| i >= 13) {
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
        let key = if c.compensation.1 == 1. && paa <= c.compensation.0 {
            0.
        } else {
            paa
        };
        let loss = match cached {
            Some((k, v)) if k == key => v,
            _ => {
                let v = model.point.loss(paa, diagnostics);
                cached = Some((key, v));
                v
            }
        };
        let channel = 1.;
        let on_axis = model.peak * channel / (km * km);
        let received = on_axis * loss.allocated;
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
                    model.point.outage(loss, threshold / on_axis),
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
            let data = [
                received,
                background,
                required,
                level.margin,
                selected as f64,
                rate,
                -db(loss.fixed),
                -db(loss.mean),
                loss.residual,
                level.outage,
                on_axis,
                -db(loss.allocated),
                saturated as f64,
            ];
            for (buf, &j) in outputs.iter_mut().zip(&ids) {
                buf[8 * i..8 * i + 8].copy_from_slice(&data[j].to_ne_bytes());
            }
        }
        if i > 0 {
            while w < windows.len() && windows[w].0 < t {
                let (s, e) = windows[w];
                let a = s.max(before);
                let b = e.min(t);
                if a < b {
                    summaries[w].integrate(&last, &row, a, b, &c.modes, c.sigma == 0.)
                }
                if e > t {
                    break;
                }
                w += 1;
            }
        }
        if saturated != 0 && w < windows.len() && windows[w].0 <= t && t < windows[w].1 {
            summaries[w].saturated_samples += 1;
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
