mod interval;
#[path = "../../j2.rs"]
mod j2;
mod search;
mod timeline;
use std::f64::consts::PI;

type V = [f64; 3];
fn dot(a: V, b: V) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
fn norm(a: V) -> f64 {
    dot(a, a).sqrt()
}
fn scale(a: V, k: f64) -> V {
    a.map(|x| x * k)
}
fn sub(a: V, b: V) -> V {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}
fn degrees(x: f64) -> f64 {
    x * 180.0 / PI
}

fn read(b: &[u8], i: usize) -> f64 {
    f64::from_be_bytes(b[8 * i..8 * i + 8].try_into().unwrap())
}

fn geometry(row: &[u8], c: [f64; 15]) -> Option<[f64; 20]> {
    let [ux, uy, uz, gx, gy, gz, radius, diameter_factor, flux, area, reflectivity, transmission, min_elev, solar_half, min_irradiance] =
        c;
    let p = [read(row, 0), read(row, 1), read(row, 2)];
    let sun = [read(row, 3), read(row, 4), read(row, 5)];
    let up = [ux, uy, uz];
    let v = sub(p, [gx, gy, gz]);
    let range = norm(v);
    if range <= 0.0 {
        return None;
    }
    let elevation = degrees((dot(v, up) / range).clamp(-1.0, 1.0).asin());
    let target_sun = degrees(dot(up, sun).clamp(-1.0, 1.0).asin());
    let direction = scale(v, -1.0 / range);
    let nadir = scale(scale(p, -1.0), 1.0 / norm(p));
    let off_nadir = degrees(dot(direction, nadir).clamp(-1.0, 1.0).acos());
    let axial = dot(p, sun);
    let shadow = axial.max(norm(sub(p, scale(sun, axial))) - radius);
    let vector = [
        sun[0] + direction[0],
        sun[1] + direction[1],
        sun[2] + direction[2],
    ];
    let n = norm(vector);
    let normal = if n < 1.0e-12 {
        [0.0; 3]
    } else {
        scale(vector, 1.0 / n)
    };
    let cosine = dot(normal, sun).max(0.0);
    let incidence = degrees(cosine.clamp(-1.0, 1.0).acos());
    let diameter = 2.0 * range * 1000.0 * diameter_factor;
    let power = if shadow >= 0.0 {
        flux * area * cosine * reflectivity * transmission
    } else {
        0.0
    };
    let ground_cosine = (elevation * PI / 180.0).sin().max(0.0);
    let irradiance = power * ground_cosine / (PI * (diameter / 2.0).powi(2));
    let output = [
        range,
        elevation,
        target_sun,
        off_nadir,
        direction[0],
        direction[1],
        direction[2],
        normal[0],
        normal[1],
        normal[2],
        n - 1.0e-12,
        shadow,
        incidence,
        ground_cosine,
        diameter,
        power,
        irradiance,
        elevation - min_elev,
        elevation - solar_half,
        irradiance - min_irradiance,
    ];
    output.iter().all(|v| v.is_finite()).then_some(output)
}

mod indexed;

#[rustler::nif]
fn abi_version() -> u32 {
    5
}

rustler::init!("Elixir.Orbital.Reflector.Models.Illumination.Native.KernelV5");
