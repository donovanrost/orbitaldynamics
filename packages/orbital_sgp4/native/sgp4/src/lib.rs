mod ephemeris;
use orbital_sgp4_model::{
    Elements, Error as SampleError, Gravity, InitError, Mode, Model as Prepared,
};
use rustler::{Binary, Encoder, Env, Error, NifResult, OwnedBinary, ResourceArc, Term};
use std::borrow::Borrow;

mod atoms {
    rustler::atoms! {ok, error, near_earth, deep_space, split}
}

struct Model {
    record: Prepared,
    utc: (i64, i64),
}
#[rustler::resource_impl]
impl rustler::Resource for Model {}

const FS: i64 = 1_000_000_000_000_000;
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

fn options(gravity: u8, mode: u8) -> NifResult<(Gravity, Mode)> {
    let gravity = match gravity {
        0 => Gravity::Wgs72Old,
        1 => Gravity::Wgs72,
        2 => Gravity::Wgs84,
        _ => return Err(Error::BadArg),
    };
    let mode = match mode {
        b'i' => Mode::Improved,
        b'a' => Mode::Afspc,
        _ => return Err(Error::BadArg),
    };
    Ok((gravity, mode))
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
    let (gravity, mode) = options(gravity, mode)?;
    let (epoch, bstar, ecc, motion) = shape;
    let (argp, incl, mo, node) = angles;
    if !(0..FS).contains(&utc.1) {
        return Err(Error::BadArg);
    }
    let elements = Elements {
        epoch_days: epoch,
        bstar,
        eccentricity: ecc,
        argument_of_perigee_rad: argp,
        inclination_rad: incl,
        mean_anomaly_rad: mo,
        mean_motion_rad_per_min: motion,
        raan_rad: node,
    };
    let record = match Prepared::new(&elements, gravity, mode) {
        Ok(record) => record,
        Err(InitError::NonFiniteInput) => return Err(Error::BadArg),
        Err(InitError::NonFiniteModel) => return Ok((atoms::error(), 254u8).encode(env)),
    };
    let d = record.diagnostics();
    let method = if d.deep_space {
        atoms::deep_space()
    } else {
        atoms::near_earth()
    };
    let diagnostics = (
        d.no_unkozai,
        d.gsto,
        method,
        d.resonance,
        i32::from(d.simplified),
    );
    let epoch_status = record.epoch_status().map_or(0, code);
    Ok((
        atoms::ok(),
        ResourceArc::new(Model { record, utc }),
        diagnostics,
        epoch_status,
    )
        .encode(env))
}

fn code(error: SampleError) -> u8 {
    match error {
        SampleError::MeanEccentricity => 1,
        SampleError::MeanMotion => 2,
        SampleError::PerturbedEccentricity => 3,
        SampleError::SemilatusRectum => 4,
        SampleError::Decayed => 6,
        SampleError::NonFinite => 254,
        SampleError::OutOfRange => 255,
    }
}

fn scalar<'a>(env: Env<'a>, model: &Model, minutes: f64) -> Term<'a> {
    match model.record.propagate(minutes).map_err(code) {
        Ok([x, y, z, vx, vy, vz]) => (atoms::ok(), ((x, y, z), (vx, vy, vz))).encode(env),
        Err(code) => (atoms::error(), code).encode(env),
    }
}

#[rustler::nif]
fn propagate<'a>(env: Env<'a>, model: ResourceArc<Model>, minutes: f64) -> NifResult<Term<'a>> {
    if model.record.diagnostics().resonance != 0 && minutes.abs() > 14_400.0 {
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
    let times = check_grid(&epochs, &rotations)?;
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
    run_grid(
        env,
        models.iter().map(|m| Ok((&m.record, m.utc))),
        epochs,
        rotations,
    )
}

fn check_grid(epochs: &[u8], rotations: &[u8]) -> NifResult<usize> {
    let times = epochs.len() / 16;
    if times == 0
        || times > MAX_SAMPLES
        || epochs.len() % 16 != 0
        || (!rotations.is_empty() && rotations.len() != times * 96)
    {
        return Err(Error::BadArg);
    }
    // Validate the common grid once, outside the object loop.
    if epochs
        .chunks_exact(16)
        .any(|t| !(0..FS).contains(&i64::from_ne_bytes(t[8..].try_into().unwrap())))
    {
        return Err(Error::BadArg);
    }
    Ok(times)
}

// Catalog.Elements layout 1. Read unaligned little-endian fields directly
// from the BEAM binary. No native model survives the current row.
const ROW_BYTES: usize = 96;
type Initialized<T> = Result<(T, (i64, i64)), u8>;

fn initialize_row(row: &[u8], gravity: Gravity, mode: Mode) -> Initialized<Prepared> {
    if row[93] != 1 {
        return Err(252);
    }
    let s = i64::from_le_bytes(row[..8].try_into().unwrap());
    let fs = i64::from_le_bytes(row[8..16].try_into().unwrap());
    let field = |offset: usize| f64::from_le_bytes(row[offset..offset + 8].try_into().unwrap());
    let (incl, node, ecc, argp, mo, motion, bstar) = (
        field(16),
        field(24),
        field(32),
        field(40),
        field(48),
        field(56),
        field(64),
    );
    // Flag 11 marks an input that cannot be projected to binary64.
    if row[95] & 8 != 0
        || !matches!(row[92], 0 | 2)
        || !(0..FS).contains(&fs)
        || !(0.0..1.0).contains(&ecc)
        || !motion.is_finite()
        || motion <= 0.0
        || !(0.0..=180.0).contains(&incl)
        || ![argp, mo, node].iter().all(|x| (0.0..=360.0).contains(x))
        || ![bstar, field(72), field(80)].iter().all(|x| x.is_finite())
    {
        return Err(253);
    }
    // Match Epoch.to_seconds and Sgp4.init, including both rounding points
    // in the Julian date sum. Reassociating loses deep-space parity.
    let utc = if s < 0 && fs > 0 {
        (s + 1) as f64 + (fs - FS) as f64 / FS as f64
    } else {
        s as f64 + fs as f64 / FS as f64
    };
    let whole = (utc / 86400.0).floor();
    let fraction = (utc - whole * 86400.0) / 86400.0;
    let days = 2451545.0 + whole + fraction - 2433281.5;
    let rad = std::f64::consts::PI / 180.0;
    let xpdotp = 1440.0 / (2.0 * std::f64::consts::PI);
    let elements = Elements {
        epoch_days: days,
        bstar,
        eccentricity: ecc,
        argument_of_perigee_rad: argp * rad,
        inclination_rad: incl * rad,
        mean_anomaly_rad: mo * rad,
        mean_motion_rad_per_min: motion / xpdotp,
        raan_rad: node * rad,
    };
    let rec = Prepared::new(&elements, gravity, mode).map_err(|_| 254u8)?;
    Ok((rec, (s, fs)))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn catalog<'a>(
    env: Env<'a>,
    config: (u32, u8, u8),
    data: Binary<'a>,
    first: usize,
    rows: usize,
    epochs: Binary<'a>,
    rotations: Binary<'a>,
) -> NifResult<Term<'a>> {
    let times = check_grid(&epochs, &rotations)?;
    let (version, gravity, mode) = config;
    let (gravity, mode) = options(gravity, mode)?;
    let count = data.len() / ROW_BYTES;
    if version != 1
        || data.len() % ROW_BYTES != 0
        || first > count
        || rows > count - first
        || rows > MAX_SAMPLES / times
    {
        return Err(Error::BadArg);
    }
    let tile = &data[first * ROW_BYTES..(first + rows) * ROW_BYTES];
    run_grid(
        env,
        tile.chunks_exact(ROW_BYTES)
            .map(|row| initialize_row(row, gravity, mode)),
        epochs,
        rotations,
    )
}

fn run_grid<'a, T: Borrow<Prepared>>(
    env: Env<'a>,
    models: impl ExactSizeIterator<Item = Initialized<T>>,
    epochs: Binary<'a>,
    rotations: Binary<'a>,
) -> NifResult<Term<'a>> {
    let times = epochs.len() / 16;
    let samples = models.len() * times;
    let mut states = OwnedBinary::new(samples * 48).ok_or(Error::RaiseAtom("enomem"))?;
    let mut status = OwnedBinary::new(samples).ok_or(Error::RaiseAtom("enomem"))?;
    let mut steps = 0;
    for (i, model) in models.enumerate() {
        let (rec, utc) = match model {
            Ok(pair) => pair,
            Err(code) => {
                status.as_mut_slice()[i * times..(i + 1) * times].fill(code);
                for slot in
                    states.as_mut_slice()[i * times * 48..(i + 1) * times * 48].chunks_exact_mut(8)
                {
                    slot.copy_from_slice(&0x7ff8_0000_0000_0000u64.to_le_bytes());
                }
                continue;
            }
        };
        let mut cursor = rec.borrow().cursor();
        for (j, time) in epochs.chunks_exact(16).enumerate() {
            // Match Epoch.diff, including a borrow across an integral second.
            let seconds = i64::from_ne_bytes(time[..8].try_into().unwrap());
            let fraction = i64::from_ne_bytes(time[8..].try_into().unwrap());
            let mut s = seconds.saturating_sub(utc.0);
            let mut fs = fraction - utc.1;
            let t = if fs == 0 {
                s as f64 / 60.0
            } else {
                if s > 0 && fs < 0 {
                    s -= 1;
                    fs += FS;
                } else if s < 0 && fs > 0 {
                    s += 1;
                    fs -= FS;
                }
                (s as f64 + fs as f64 / FS as f64) / 60.0
            };
            steps += cursor.resonance_steps(t);
            if steps > MAX_STEPS {
                return Ok(atoms::split().encode(env));
            }
            let k = i * times + j;
            let (state, code) = match cursor.propagate(t).map_err(code) {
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
