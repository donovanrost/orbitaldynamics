use crate::gravity::{self, Jet, MuKm3PerS2, PositionKm, Scalar};
use num_dual::{Dual64, DualNum};
use quantity as q;
use quantity_study::*;
use uom::si::{self, f64 as u};

impl Scalar for Dual64 {
    fn finite(self) -> bool {
        self.re.is_finite() && self.eps.is_finite()
    }
    fn positive(self) -> bool {
        self.re > 0.
    }
    fn negative(self) -> bool {
        self.re < 0.
    }
    fn negative_inverse_sqrt(self) -> Self {
        -self.sqrt().recip()
    }
}

fn close(actual: f64, expected: f64) {
    assert!(
        (actual - expected).abs() <= 1e-13 * expected.abs(),
        "{actual} vs {expected}"
    );
}

const MU: f64 = 398600.4418;
const KM: [f64; 3] = [6000., 3000., 2000.];

pub fn orbit() {
    let km = q::KILO * q::METER;
    let metres = KM.map(|x| x * 1000.);
    let from_si = PositionKm(metres.map(|m| m / 1000.));
    let parameter = MuKm3PerS2(398600441800000. / 1e9);
    assert_eq!(parameter.0, MU);
    let ordinary = gravity::acceleration(PositionKm(KM), MuKm3PerS2(MU))
        .unwrap()
        .0;
    for coordinates in [
        metres.map(|m| u::Length::new::<si::length::meter>(m).get::<si::length::kilometer>()),
        metres.map(|m| (m * q::METER).convert_into(km)),
        from_si.0,
    ] {
        assert_eq!(
            gravity::acceleration(PositionKm(coordinates), parameter)
                .unwrap()
                .0,
            ordinary
        );
    }
    assert!(gravity::acceleration(PositionKm([0.; 3]), MuKm3PerS2(MU)).is_none());

    // The same x partial, with the independent variable supplied in metres.
    let Jet(_, slope, _) = gravity::gravity(
        PositionKm([
            Jet(KM[0], 0.001, 0.),
            Jet(KM[1], 0., 0.),
            Jet(KM[2], 0., 0.),
        ]),
        MuKm3PerS2(Jet(MU, 0., 0.)),
    )
    .unwrap()
    .0[0];
    let narrow = GradientPerS2(slope * 1000.);
    let per_metre = u::Acceleration::new::<si::acceleration::kilometer_per_second_squared>(slope)
        / u::Length::new::<si::length::meter>(1.);
    let unit = u::Frequency::new::<si::frequency::hertz>(1.);
    let scaled: u::Ratio = per_metre / (unit * unit);
    let (a, gradient): (
        q::Acceleration,
        q::Quantity<f64, q::SIUnit<-2, 0, 0, 0, 0, 0, 0>>,
    ) = q::ad::first_derivative(
        |x| {
            let r = [
                x.convert_into(km),
                Dual64::from_re(KM[1]),
                Dual64::from_re(KM[2]),
            ];
            let ax = gravity::gravity(PositionKm(r), MuKm3PerS2(Dual64::from_re(MU)))
                .unwrap()
                .0[0];
            q::Acceleration::new(ax * 1000.)
        },
        metres[0] * q::METER,
    );
    close(
        a.convert_into(q::METER / q::SECOND / q::SECOND),
        ordinary[0] * 1000.,
    );
    let expected = MU / 7000_f64.powi(3) * (3. * (KM[0] / 7000.).powi(2) - 1.);
    for g in [
        narrow.0,
        scaled.get::<si::ratio::ratio>(),
        gradient.convert_into(q::HERTZ * q::HERTZ),
    ] {
        close(g, expected);
    }
    println!("dax/dx = {expected:.12e} /s²");
}

pub fn battery() {
    use si::{
        energy::watt_hour,
        information::{bit, megabyte},
        power::watt,
        time::hour,
    };
    assert_eq!(u::Information::new::<bit>(8_000_000.).get::<megabyte>(), 1.);
    let wh = q::WATT * q::HOUR;
    for (watts, charge, slope) in [
        (9., 99., Some(1.)),
        (10., 100., None),
        (11., 100., Some(0.)),
    ] {
        let narrow = PowerW(watts).over(Seconds(3600.));
        let work: u::Energy = u::Power::new::<watt>(watts) * u::Time::new::<hour>(1.);
        let elapsed: u::Time = work / u::Power::new::<watt>(watts);
        // Differentiate the smooth branch before applying the acceptance rule.
        let (gain, duration): (q::Energy, q::Time) =
            q::ad::first_derivative(|p| p * q::HOUR, watts * q::WATT);
        for (gain_wh, hours) in [
            (narrow.0 / 3600., narrow.0 / watts / 3600.),
            (work.get::<watt_hour>(), elapsed.get::<hour>()),
            (gain.convert_into(wh), duration.convert_into(q::HOUR)),
        ] {
            assert_eq!((90. + gain_wh).min(100.), charge);
            assert_eq!(
                if watts < 10. {
                    Some(hours)
                } else if watts > 10. {
                    Some(0.)
                } else {
                    None
                },
                slope
            );
        }
    }
}
