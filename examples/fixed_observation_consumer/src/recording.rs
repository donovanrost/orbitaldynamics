//! Read the fixed OBS v4 profile. The research monitor has no input here.
use super::*;
use tag::{Gps, ScenarioEpoch};
pub struct Recording {
    pub epoch: ScenarioEpoch,
    pub prior: nav::Prior,
    pub fixes: [Option<nav::Fix>; 6],
    pub plans: [shadow::Frame; 2],
    pub packets: Vec<Delivery>,
}
pub fn word(b: &[u8], i: usize) -> u64 {
    u64::from_le_bytes(b[i..i + 8].try_into().unwrap())
}
pub fn floats<const N: usize>(b: &[u8], i: usize) -> [f64; N] {
    std::array::from_fn(|j| f64::from_bits(word(b, i + 8 * j)))
}
pub const REFERENCE: [f64; 10] = [1., 0., 0., 0., 0., 0., 0., 0., 0., 0.];
impl Recording {
    pub fn read() -> Self {
        let b = include_bytes!("../input.bin");
        assert_eq!(b.len(), 2658 + 371 * 309);
        assert_eq!(&b[..9], b"OBS\x04\x01\x01\x02\x02\x02");
        assert_eq!(word(b, 9), T);
        let epoch = ScenarioEpoch(Gps(word(b, 17) as i64));
        assert_eq!(epoch.0.0, 820929618000000000);
        let prior = nav::Prior {
            tag: word(b, 25) as i64,
            last_accepted: word(b, 33) as i64,
            state: floats(b, 41),
            factor: floats(b, 89),
        };
        assert_eq!((prior.tag, prior.last_accepted), (epoch.0.0, epoch.0.0));
        let mut covariance = [[0.; 6]; 6];
        for (i, row) in covariance.iter_mut().enumerate() {
            let sigma = if i < 3 { 0.005 } else { 0.00005 };
            row[i] = sigma * sigma;
        }
        let fixes = std::array::from_fn(|i| {
            let at = 257 + 56 * i;
            let tag = word(b, at) as i64;
            assert_eq!(tag, prior.tag + (i as i64 + 1) * nav::MINUTE);
            Some(nav::Fix {
                tag,
                value: floats(b, at + 8),
                covariance,
            })
        });
        let plans = std::array::from_fn(|i| {
            let start = 593 + i * shadow::SIZE;
            b[start..start + shadow::SIZE].try_into().unwrap()
        });
        assert_eq!(b[2657], 0);
        let packets = b[2658..]
            .as_chunks::<309>()
            .0
            .iter()
            .enumerate()
            .map(|(k, r)| {
                let t = k as u64 * T;
                assert_eq!(
                    [
                        word(r, 0),
                        word(r, 8),
                        word(r, 16),
                        word(r, 25),
                        word(r, 33),
                        word(r, 129),
                        word(r, 137)
                    ],
                    [t, t, t + 1000, t, 50, t, t]
                );
                assert_eq!((r[24], r[145], r[146]), (2, 1, 0));
                assert_eq!(floats(r, 147), REFERENCE);
                assert_eq!(r[227..308], [0; 81]);
                assert_eq!(r[308], 16);
                Delivery::new(t, Q(floats(r, 41)), V(floats(r, 73)), floats(r, 97))
            })
            .collect();
        Self {
            epoch,
            prior,
            fixes,
            plans,
            packets,
        }
    }
    pub fn edit(&mut self, name: Case) {
        match name {
            Case::Exact | Case::Lapse => {
                self.fixes[1..].fill(None);
                if name == Case::Lapse {
                    let i = shadow::layout::HI;
                    self.plans[1][i..i + 8].copy_from_slice(&(360 * T + 1).to_le_bytes());
                }
            }
            Case::Expired => self.fixes.fill(None),
            Case::Fix => self.fixes[0].as_mut().unwrap().value[0] += 0.001,
            Case::Rate => self.packets[17].gyro.as_mut().unwrap().value.0[2] += 0.0001,
            Case::Before => self.epoch.0.0 += 1,
            Case::Overflow => {
                self.epoch.0.0 = i64::MAX;
                self.prior.tag = i64::MAX;
                self.prior.last_accepted = i64::MAX;
            }
            Case::Swapped => self.packets.swap(7, 8),
            Case::OffGrid => self.fixes[0].as_mut().unwrap().tag -= 1,
            _ => (),
        }
    }
}
