mod interval;
mod search;
mod sizing;
#[cfg(test)]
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
#[cfg(test)]
fn degrees(x: f64) -> f64 {
    x * 180.0 / PI
}

fn read(b: &[u8], i: usize) -> f64 {
    f64::from_be_bytes(b[8 * i..8 * i + 8].try_into().unwrap())
}

mod indexed;

#[rustler::nif]
fn abi_version() -> u32 {
    9
}

rustler::init!("Elixir.Orbital.Reflector.Models.Illumination.Native.KernelV9");
