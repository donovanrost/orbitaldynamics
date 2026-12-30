mod interval;
mod search;
mod sizing;
type V = [f64; 3];
fn read(b: &[u8], i: usize) -> f64 {
    f64::from_be_bytes(b[8 * i..8 * i + 8].try_into().unwrap())
}

mod indexed;

#[rustler::nif]
fn abi_version() -> u32 {
    9
}

rustler::init!("Elixir.Orbital.Reflector.Models.Illumination.Native.KernelV9");
