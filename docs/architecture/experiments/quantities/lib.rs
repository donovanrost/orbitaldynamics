//! Isolated boundary experiment. Preserve canonical MB and Wh on replay.
#![no_std]

use orbital_resources_projection::{Error, Step};

#[derive(Clone, Copy)]
#[repr(transparent)]
pub struct ProducedMb(f64);
#[derive(Clone, Copy)]
#[repr(transparent)]
pub struct OfferedMb(f64);
#[derive(Clone, Copy)]
#[repr(transparent)]
pub struct DeltaWh(f64);

fn finite(x: f64) -> Result<f64, Error> {
    if x.is_finite() {
        Ok(x)
    } else {
        Err(Error::NonFinite)
    }
}
fn amount(x: f64) -> Result<f64, Error> {
    if finite(x)? < 0. {
        Err(Error::Negative)
    } else {
        Ok(x)
    }
}
impl ProducedMb {
    pub fn from_mb(x: f64) -> Result<Self, Error> {
        amount(x).map(Self)
    }
    pub fn from_bits(x: f64) -> Result<Self, Error> {
        Self::from_mb(amount(x)? / 8_000_000.)
    }
}
impl OfferedMb {
    pub fn from_mb(x: f64) -> Result<Self, Error> {
        amount(x).map(Self)
    }
}
impl DeltaWh {
    pub fn from_wh(x: f64) -> Result<Self, Error> {
        finite(x).map(Self)
    }
}

#[derive(Clone, Copy)]
pub struct Change {
    pub produced: ProducedMb,
    pub offered: OfferedMb,
    pub delta: DeltaWh,
}
impl Change {
    pub fn checked([made, offer, delta]: [f64; 3]) -> Result<Self, Error> {
        Ok(Self {
            produced: ProducedMb::from_mb(made)?,
            offered: OfferedMb::from_mb(offer)?,
            delta: DeltaWh::from_wh(delta)?,
        })
    }

    pub fn fields(self) -> [f64; 3] {
        [self.produced.0, self.offered.0, self.delta.0]
    }

    pub fn decode(row: &[u8; 24]) -> Result<Step, Error> {
        let fields = row.as_chunks::<8>().0;
        let [produced_mb, offered_mb, battery_delta_wh] =
            Self::checked(core::array::from_fn(|i| f64::from_ne_bytes(fields[i])))?.fields();
        Ok(Step {
            produced_mb,
            offered_mb,
            battery_delta_wh,
        })
    }

    // Deliberately normalize existing inputs to measure replay damage.
    #[cfg(feature = "units")]
    pub fn via_uom(self) -> [f64; 3] {
        use uom::si::{
            energy::watt_hour,
            f64::{Energy, Information},
            information::megabyte,
        };
        let mb = |x| Information::new::<megabyte>(x).get::<megabyte>();
        [
            mb(self.produced.0),
            mb(self.offered.0),
            Energy::new::<watt_hour>(self.delta.0).get::<watt_hour>(),
        ]
    }

    #[cfg(feature = "host")]
    pub fn via_quantity(self) -> [f64; 3] {
        use quantity::{HOUR, WATT};
        // The SI basis has no information unit. Keep the two domain volumes.
        let wh = WATT * HOUR;
        [
            self.produced.0,
            self.offered.0,
            (self.delta.0 * wh).convert_into(wh),
        ]
    }
}

// Distinct meanings used by the external compile probes.
pub struct TorqueNm(pub f64);
pub struct EnergyJ(pub f64);
pub struct AbsoluteK(pub f64);
pub struct DifferenceK(pub f64);
pub struct Radians(pub f64);
pub struct Hertz(pub f64);
pub struct GradientPerS2(pub f64);
pub struct AccelerationMPerS2(pub f64);
pub struct PowerW(pub f64);
pub struct Seconds(pub f64);
impl PowerW {
    pub fn over(self, time: Seconds) -> EnergyJ {
        EnergyJ(self.0 * time.0)
    }
}
