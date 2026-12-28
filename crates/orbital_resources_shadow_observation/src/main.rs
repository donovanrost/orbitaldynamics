//! Private host replay port. Packet lengths are network order for Erlang.
use orbital_resources_shadow_observation::{SIZE, decide, encode, prepare};
use std::io::{self, Read, Write};

fn main() -> io::Result<()> {
    let mut input = io::stdin().lock();
    let mut output = io::stdout().lock();
    let mut frame = [0; SIZE];
    let mut result = Vec::with_capacity(418);
    let mut header = [0; 4];
    while input.read(&mut header[..1])? != 0 {
        input.read_exact(&mut header[1..])?;
        if u32::from_be_bytes(header) as usize != SIZE {
            return Err(io::ErrorKind::InvalidData.into());
        }
        input.read_exact(&mut frame)?;
        result.clear();
        encode(&decide(&prepare(&frame)), |bytes| {
            result.extend_from_slice(bytes)
        });
        output.write_all(&(result.len() as u32).to_be_bytes())?;
        output.write_all(&result)?;
        output.flush()?;
    }
    Ok(())
}
