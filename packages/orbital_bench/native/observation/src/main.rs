//! Host-only recording format and whole-observation Port.
#![forbid(unsafe_code)]
mod tape;
use std::io::{self, Read, Write};
use tape::{Case, Tape, replay};

fn run(case: &str, input: &[u8]) -> io::Result<Vec<u8>> {
    if case == "nadir" {
        return tape::moving_replay(input);
    }
    if input.starts_with(tape::MAGIC) {
        let mut sensors = tape::Sensors::decode(input)?;
        match case {
            "nominal" => {}
            "single" => sensors.paired = false,
            _ => return Err(io::ErrorKind::InvalidInput.into()),
        }
        return sensors.replay();
    }
    let case = Case::parse(case).ok_or(io::ErrorKind::InvalidInput)?;
    Ok(replay(&Tape::decode(input, case)?))
}

fn main() -> io::Result<()> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    let mut out = io::stdout().lock();
    match &args[..] {
        [case, path] => out.write_all(&run(case, &std::fs::read(path)?)?),
        [flag] if flag == "--port" => {
            let mut input = io::stdin().lock();
            let mut header = [0; 4];
            let mut buf = Vec::new();
            while input.read(&mut header[..1])? != 0 {
                input.read_exact(&mut header[1..])?;
                let n = u32::from_be_bytes(header) as usize;
                if n > 128 * 1024 {
                    return Err(io::ErrorKind::InvalidData.into());
                }
                buf.resize(n, 0);
                input.read_exact(&mut buf)?;
                let reply = if buf.is_empty() {
                    Vec::new()
                } else {
                    let i = buf
                        .iter()
                        .position(|&b| b == 0)
                        .ok_or(io::ErrorKind::InvalidInput)?;
                    run(
                        std::str::from_utf8(&buf[..i]).map_err(|_| io::ErrorKind::InvalidInput)?,
                        &buf[i + 1..],
                    )?
                };
                out.write_all(&(reply.len() as u32).to_be_bytes())?;
                out.write_all(&reply)?;
                out.flush()?;
            }
            Ok(())
        }
        _ => Err(io::ErrorKind::InvalidInput.into()),
    }
}
