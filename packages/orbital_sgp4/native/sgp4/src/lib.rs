mod vallado;
use rustler::{Binary, Encoder, Env, Error, NifResult, OwnedBinary, ResourceArc, Term};
use vallado::{ElsetRec, GravConstType};

mod atoms {
    rustler::atoms! {ok, error, near_earth, deep_space, split}
}

struct Model {
    record: ElsetRec,
    utc: (i64, i64),
}
#[rustler::resource_impl]
impl rustler::Resource for Model {}

const FS: i64 = 1_000_000_000_000_000;
const MAX_MINUTES: f64 = 2_000_000.0;
const MAX_SAMPLES: usize = 32_768;
const MAX_STEPS: usize = 16_384;

#[rustler::nif]
fn abi_version() -> u32 {
    2
}

#[rustler::nif]
fn sample_limit() -> usize {
    MAX_SAMPLES
}

#[rustler::nif]
fn build() -> (&'static str, &'static str, &'static str, usize) {
    (
        env!("SGP4_RUSTC"),
        env!("CARGO_PKG_VERSION"),
        env!("SGP4_PROFILE"),
        std::mem::size_of::<Model>(),
    )
}

#[rustler::nif]
fn init<'a>(
    env: Env<'a>,
    gravity: u8,
    mode: u8,
    utc: (i64, i64),
    shape: (f64, f64, f64, f64),
    angles: (f64, f64, f64, f64),
) -> NifResult<Term<'a>> {
    let gravity = match gravity {
        0 => GravConstType::Wgs72old,
        1 => GravConstType::Wgs72,
        2 => GravConstType::Wgs84,
        _ => return Err(Error::BadArg),
    };
    let (epoch, bstar, ecc, motion) = shape;
    let (argp, incl, mo, node) = angles;
    if !matches!(mode, b'i' | b'a')
        || !(0..FS).contains(&utc.1)
        || ![epoch, bstar, ecc, argp, incl, mo, motion, node]
            .iter()
            .all(|x| x.is_finite())
    {
        return Err(Error::BadArg);
    }
    let mut record = ElsetRec::default();
    vallado::sgp4init(
        gravity,
        mode as char,
        epoch,
        bstar,
        ecc,
        argp,
        incl,
        mo,
        motion,
        node,
        &mut record,
    );
    if !record.no_unkozai.is_finite() || !record.gsto.is_finite() {
        return Ok((atoms::error(), 254u8).encode(env));
    }
    let method = if record.method == 'd' {
        atoms::deep_space()
    } else {
        atoms::near_earth()
    };
    let diagnostics = (
        record.no_unkozai,
        record.gsto,
        method,
        record.irez,
        record.isimp,
    );
    Ok((
        atoms::ok(),
        ResourceArc::new(Model { record, utc }),
        diagnostics,
        record.error,
    )
        .encode(env))
}

fn evaluate(record: &mut ElsetRec, minutes: f64) -> Result<[f64; 6], u8> {
    if !(minutes.abs() <= MAX_MINUTES) {
        return Err(255);
    }
    let (mut r, mut v) = ([0.0; 3], [0.0; 3]);
    vallado::sgp4(record, minutes, &mut r, &mut v);
    if record.error != 0 {
        return Err(record.error as u8);
    }
    let state = [r[0], r[1], r[2], v[0], v[1], v[2]];
    if state.iter().all(|n| n.is_finite()) {
        Ok(state)
    } else {
        Err(254)
    }
}

fn scalar<'a>(env: Env<'a>, model: &Model, minutes: f64) -> Term<'a> {
    let mut record = model.record;
    match evaluate(&mut record, minutes) {
        Ok([x, y, z, vx, vy, vz]) => (atoms::ok(), ((x, y, z), (vx, vy, vz))).encode(env),
        Err(code) => (atoms::error(), code).encode(env),
    }
}

#[rustler::nif]
fn propagate<'a>(env: Env<'a>, model: ResourceArc<Model>, minutes: f64) -> NifResult<Term<'a>> {
    if model.record.irez != 0 && minutes.abs() > 14_400.0 {
        return Err(Error::BadArg);
    }
    Ok(scalar(env, &model, minutes))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn propagate_dirty<'a>(env: Env<'a>, model: ResourceArc<Model>, minutes: f64) -> Term<'a> {
    scalar(env, &model, minutes)
}

fn read(bytes: &[u8]) -> f64 {
    f64::from_ne_bytes(bytes[..8].try_into().unwrap())
}

fn rotate(s: [f64; 6], rotation: &[u8]) -> [f64; 6] {
    let mut out = [0.0; 6];
    for (i, row) in rotation[..72].chunks_exact(24).enumerate() {
        let (a, b, c) = (read(row), read(&row[8..]), read(&row[16..]));
        for j in [0, 3] {
            out[i + j] = a * s[j] + b * s[j + 1] + c * s[j + 2];
        }
    }
    let (x, y, z) = (
        read(&rotation[72..]),
        read(&rotation[80..]),
        read(&rotation[88..]),
    );
    out[3] -= y * out[2] - z * out[1];
    out[4] -= z * out[0] - x * out[2];
    out[5] -= x * out[1] - y * out[0];
    out
}

#[rustler::nif(schedule = "DirtyCpu")]
fn batch<'a>(
    env: Env<'a>,
    handles: Term<'a>,
    epochs: Binary<'a>,
    rotations: Binary<'a>,
) -> NifResult<Term<'a>> {
    let times = epochs.len() / 16;
    if times == 0
        || times > MAX_SAMPLES
        || epochs.len() % 16 != 0
        || (!rotations.is_empty() && rotations.len() != times * 96)
    {
        return Err(Error::BadArg);
    }
    let mut list = handles;
    let mut models = Vec::new();
    while !list.is_empty_list() {
        if models.len() >= MAX_SAMPLES / times {
            return Err(Error::BadArg);
        }
        let (head, tail) = list.list_get_cell()?;
        models.push(head.decode::<ResourceArc<Model>>()?);
        list = tail;
    }
    let samples = models.len() * times;
    let mut states = OwnedBinary::new(samples * 48).ok_or(Error::RaiseAtom("enomem"))?;
    let mut status = OwnedBinary::new(samples).ok_or(Error::RaiseAtom("enomem"))?;
    let mut steps = 0;
    for (i, model) in models.iter().enumerate() {
        let mut rec = model.record;
        for (j, time) in epochs.chunks_exact(16).enumerate() {
            // Match Epoch.diff, including a borrow across an integral second.
            let seconds = i64::from_ne_bytes(time[..8].try_into().unwrap());
            let fraction = i64::from_ne_bytes(time[8..].try_into().unwrap());
            if !(0..FS).contains(&fraction) {
                return Err(Error::BadArg);
            }
            let mut s = seconds.saturating_sub(model.utc.0);
            let mut fs = fraction - model.utc.1;
            if s > 0 && fs < 0 {
                s -= 1;
                fs += FS;
            } else if s < 0 && fs > 0 {
                s += 1;
                fs -= FS;
            }
            let t = (s as f64 + fs as f64 / FS as f64) / 60.0;
            if rec.irez != 0 && t.abs() <= MAX_MINUTES {
                // dspace restarts at epoch on a reversal or a move closer to epoch.
                let start = if t * rec.atime > 0.0 && t.abs() >= rec.atime.abs() {
                    rec.atime
                } else {
                    0.0
                };
                steps += ((t - start).abs() / 720.0) as usize;
                if steps > MAX_STEPS {
                    return Ok(atoms::split().encode(env));
                }
            }
            let k = i * times + j;
            let (state, code) = match evaluate(&mut rec, t) {
                Ok(s) if rotations.is_empty() => (s, 0),
                Ok(s) => (rotate(s, &rotations[j * 96..]), 0),
                Err(code) => ([f64::from_bits(0x7ff8_0000_0000_0000); 6], code),
            };
            status.as_mut_slice()[k] = code;
            for (slot, n) in states.as_mut_slice()[48 * k..48 * (k + 1)]
                .chunks_exact_mut(8)
                .zip(state)
            {
                slot.copy_from_slice(&n.to_le_bytes());
            }
        }
    }
    Ok((
        Binary::from_owned(states, env),
        Binary::from_owned(status, env),
    )
        .encode(env))
}

rustler::init!("Elixir.Orbital.Sgp4.Native.V2");
