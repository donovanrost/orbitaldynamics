//! Private host replay port. Packet lengths are network order for Erlang.
use orbital_resources_shadow_observation::{Decision, SIZE, decide, prepare};
use std::io::{self, Read, Write};

fn encode(d: &Decision) -> Vec<u8> {
    let mut out = vec![d.outcome as u8];
    out.extend(d.reasons.to_le_bytes());
    out.push(d.deadline.is_some() as u8);
    out.extend(d.deadline.unwrap_or_default().to_le_bytes());
    out.push(d.proposal.is_some() as u8);
    out.extend(d.proposal.unwrap_or([0; 67]));
    out.push(d.latest.is_some() as u8);
    out.push(d.clock.is_some() as u8);
    out.extend(d.age_mask.to_le_bytes());
    out.extend(d.unknown.to_le_bytes());
    out.extend(d.labels);
    out.extend(d.latest.unwrap_or_default().to_le_bytes());
    for x in d
        .clock
        .unwrap_or_default()
        .into_iter()
        .chain(d.ages)
        .chain(d.limits)
    {
        out.extend(x.to_le_bytes());
    }
    for x in d.drift {
        out.extend(x.to_le_bytes());
    }
    for x in d.margins {
        out.extend(x.to_le_bytes());
    }
    out
}

fn main() -> io::Result<()> {
    let mut input = io::stdin().lock();
    let mut output = io::stdout().lock();
    let mut frame = [0; SIZE];
    let mut header = [0; 4];
    while input.read(&mut header[..1])? != 0 {
        input.read_exact(&mut header[1..])?;
        if u32::from_be_bytes(header) as usize != SIZE {
            return Err(io::ErrorKind::InvalidData.into());
        }
        input.read_exact(&mut frame)?;
        let result = encode(&decide(&prepare(&frame)));
        output.write_all(&(result.len() as u32).to_be_bytes())?;
        output.write_all(&result)?;
        output.flush()?;
    }
    Ok(())
}
