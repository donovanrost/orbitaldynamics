//! Offline whole-arc replay for trusted experiment inputs. All fields little endian.
//! Arc: count u32, mode u8, prior (two i64, 27 doubles), then count ticks.
//! Tick: i64, presence byte, optional fix (i64 and 42 doubles).
//! Result: status byte, NIS (NaN if absent), validity byte, two tags, three
//! u32 counts and 27 doubles. Before initialization only status and NIS.
use orbital_estimation_navigation::*;
use std::io::{self, BufRead, Read, Write};
struct Host;
impl Sqrt for Host {
    fn sqrt(x: f64) -> f64 {
        x.sqrt()
    }
}
fn read<const N: usize>(r: &mut impl Read) -> [u8; N] {
    let mut bytes = [0; N];
    r.read_exact(&mut bytes).unwrap();
    bytes
}
fn numbers<const N: usize>(r: &mut impl Read) -> [f64; N] {
    core::array::from_fn(|_| f64::from_le_bytes(read(r)))
}
fn main() {
    let mut input = io::stdin().lock();
    let mut out = io::BufWriter::new(io::stdout().lock());
    let mut scratch = Scratch::default();
    while !input.fill_buf().unwrap().is_empty() {
        let count = read(&mut input);
        let [mode] = read(&mut input);
        let mut n = if mode == 1 {
            Navigator::<Host>::gnss_minute_unedited()
        } else {
            Navigator::gnss_minute()
        };
        let p = Prior {
            tag: i64::from_le_bytes(read(&mut input)),
            last_accepted: i64::from_le_bytes(read(&mut input)),
            state: numbers(&mut input),
            factor: numbers(&mut input),
        };
        if mode != 2 {
            n.initialize(&p).unwrap();
        }
        for _ in 0..u32::from_le_bytes(count) {
            let t = i64::from_le_bytes(read(&mut input));
            let f = (read::<1>(&mut input) == [1]).then(|| Fix {
                tag: i64::from_le_bytes(read(&mut input)),
                value: numbers(&mut input),
                covariance: core::array::from_fn(|_| numbers(&mut input)),
            });
            let r = n.step(t, f.as_ref(), &mut scratch);
            out.write_all(&[r.status as u8]).unwrap();
            out.write_all(&r.nis.unwrap_or(f64::NAN).to_le_bytes())
                .unwrap();
            if let Some(e) = n.estimate() {
                out.write_all(&[e.valid as u8]).unwrap();
                for v in [e.orbit.tag, e.orbit.last_accepted] {
                    out.write_all(&v.to_le_bytes()).unwrap();
                }
                for v in [e.accepted, e.rejected, e.missing] {
                    out.write_all(&v.to_le_bytes()).unwrap();
                }
                for v in e.orbit.state.iter().chain(&e.orbit.factor) {
                    out.write_all(&v.to_le_bytes()).unwrap();
                }
            }
        }
    }
    out.flush().unwrap();
}
