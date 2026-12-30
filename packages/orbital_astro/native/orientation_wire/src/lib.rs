//! Shared decoding of Orbital.Astro.EarthOrientation.Timeline's immutable binaries.
use orbital_orientation::{Scale, Table};

pub fn table<'a>(header: &'a [u8], cip: &'a [u8], days: &'a [u8]) -> Option<Table<'a>> {
    Table::from_prevalidated_days(header, cip, days)
}

pub fn fixed(bytes: &[u8]) -> Option<Option<[f64; 5]>> {
    match bytes.len() {
        0 => Some(None),
        40 => Some(Some(std::array::from_fn(|i| {
            f64::from_ne_bytes(bytes[i * 8..][..8].try_into().unwrap())
        }))),
        _ => None,
    }
}

pub fn scale(code: u8) -> Option<Scale> {
    match code {
        0 => Some(Scale::Utc),
        1 => Some(Scale::Tai),
        2 => Some(Scale::Tt),
        _ => None,
    }
}

pub fn leaps(bytes: &[u8]) -> Option<&[u8]> {
    (bytes.len() % 24 == 0 && bytes.len() <= 24000).then_some(bytes)
}
