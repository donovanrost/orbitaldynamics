use super::policy::*;
use orbital_attitude_control::*;
use orbital_foundation_rotation::{Quaternion, RadPerSec, RadPerSec2, Reference, Vector3};

pub struct Reader<'a>(pub &'a [u64]);
impl Reader<'_> {
    pub fn take(&mut self) -> Option<u64> {
        let (word, rest) = self.0.split_first()?;
        self.0 = rest;
        Some(*word)
    }
    fn vector<const M: usize>(&mut self) -> Option<[f64; M]> {
        let (words, rest) = self.0.split_first_chunk::<M>()?;
        self.0 = rest;
        Some(words.map(f64::from_bits))
    }
    fn read<V>(
        &mut self,
        value: impl FnOnce(&mut Self) -> Option<V>,
    ) -> Option<Option<Message<V>>> {
        if self.take()? == 0 {
            return Some(None);
        }
        Some(Some(Message {
            sample: self.take()?,
            arrival: self.take()?,
            valid: self.take()? != 0,
            value: value(self)?,
        }))
    }
    pub fn input(&mut self) -> Option<Input> {
        Some(Input {
            now: self.take()?,
            hold: self.take()?,
            estimate: self.read(|r| {
                Some(Estimate {
                    attitude: Quaternion(r.vector()?),
                    body_rate: Vector3(r.vector()?),
                })
            })?,
            feedback: self.read(|r| r.vector())?,
            reference: self.read(|r| {
                Some(Reference {
                    attitude: Quaternion(r.vector()?),
                    rate_inertial_rad_s: RadPerSec::new(Vector3(r.vector()?)),
                    acceleration_inertial_rad_s2: RadPerSec2::new(Vector3(r.vector()?)),
                })
            })?,
        })
    }
}
