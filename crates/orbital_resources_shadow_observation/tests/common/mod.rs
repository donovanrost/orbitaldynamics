use orbital_resources_shadow_observation::*;
pub const GOLDEN: &[u8] = include_bytes!(
    "../../../../packages/orbital_resources/test/fixtures/shadow_observation/replay.bin"
);
pub fn records() -> impl Iterator<Item = (&'static str, &'static Frame, &'static [u8])> {
    GOLDEN.as_chunks::<{ 32 + SIZE + 82 }>().0.iter().map(|r| {
        (
            std::str::from_utf8(&r[..32])
                .unwrap()
                .trim_end_matches('\0'),
            r[32..32 + SIZE].try_into().unwrap(),
            &r[32 + SIZE..],
        )
    })
}
pub fn frame(id: &str) -> Frame {
    *records().find(|r| r.0 == id).unwrap().1
}
pub fn put(f: &mut Frame, i: usize, x: u64) {
    f[i..i + 8].copy_from_slice(&x.to_le_bytes());
}

pub struct SplitMix(pub u64);
impl SplitMix {
    pub fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9e3779b97f4a7c15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94d049bb133111eb);
        z ^ (z >> 31)
    }
}
