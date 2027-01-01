//! Independent attitude test oracles and frozen fixture decoders.
//! Only the host tests and target build script allocate to parse JSON.
#![no_std]
#![forbid(unsafe_code)]

extern crate alloc;

mod json;
pub mod rotations;
pub use json::Json;

/// One recorded four-wheel acquisition sample in the ground tape's column order.
pub struct TapeRow {
    pub time: f64,
    pub attitude: [f64; 4],
    pub rate: [f64; 3],
    pub feedback: [f64; 4],
    pub command: [f64; 3],
    pub reaction: [f64; 3],
    pub requested: [f64; 4],
    pub limited: [f64; 4],
    pub angle: f64,
    pub rate_error: f64,
    pub reference: [f64; 10],
}

impl TapeRow {
    pub fn parse(line: &str) -> Self {
        let mut numbers = line.split_whitespace().map(|x| x.parse::<f64>().unwrap());
        fn read<const N: usize>(it: &mut impl Iterator<Item = f64>) -> [f64; N] {
            core::array::from_fn(|_| it.next().unwrap())
        }
        let row = Self {
            time: numbers.next().unwrap(),
            attitude: read(&mut numbers),
            rate: read(&mut numbers),
            feedback: read(&mut numbers),
            command: read(&mut numbers),
            reaction: read(&mut numbers),
            requested: read(&mut numbers),
            limited: read(&mut numbers),
            angle: numbers.next().unwrap(),
            rate_error: numbers.next().unwrap(),
            reference: read(&mut numbers),
        };
        assert!(numbers.next().is_none());
        row
    }
}
