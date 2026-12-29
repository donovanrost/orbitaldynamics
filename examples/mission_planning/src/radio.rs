use super::{Input, orbit::los};
use orbital_attitude_slew::{Q, V};
use orbital_events_access::{Arc, Site};
use orbital_link_pass::*;
pub struct Link<'a> {
    pub arc: &'a Arc<'a>,
    pub station: Site,
    pub hold: [f64; 2],
    pub axes: Triad,
    pub radio: Radio,
    pub clock: Clock,
    pub policy: Policy,
}
impl<'a> Link<'a> {
    pub fn new(
        p: &Input,
        arc: &'a Arc<'a>,
        station: Site,
        hold: [f64; 2],
        attitude: Q,
        mount: Q,
    ) -> Self {
        let axes = Triad(Triad::from_rotation(mount).0.map(|v| attitude.rotate(v)));
        let terminal = |peak_dbi, width_deg| Terminal {
            pattern: Pattern::Gaussian {
                peak_dbi,
                width_deg,
                floor_dbi: -25.,
            },
            polarization: 1.,
        };
        let radio = Radio {
            spacecraft: terminal(6., 120.),
            ground: terminal(12., 30.),
            frequency_hz: p["frequency_hz"][0],
            transmit_power_w: p["power_w"][0],
            line_loss_db: 1.,
            system_temperature_k: 250.,
        };
        let clock = Transmission {
            threshold: Threshold::EsN0(2.),
            implementation_loss_db: 0.,
            modulation_loss_db: 0.,
            required_margin_db: 1.,
            net_bits_per_symbol: 1.,
            roll_off: 0.25,
            allocated_bandwidth_hz: 5e6,
        }
        .prepare(&p["clock_sps"])
        .unwrap()[0];
        Self {
            arc,
            station,
            hold,
            axes,
            radio,
            clock,
            policy: Policy {
                minimum_elevation_deg: p["station_deg"][2],
                acquisition_s: p["acquisition_s"][0],
            },
        }
    }
    pub fn geometry(&self, t: f64) -> Geometry {
        assert!((self.hold[0]..=self.hold[1]).contains(&t));
        let l = self.arc.look(self.station, t).unwrap();
        let los = los(&l);
        let z = los.scale(-1.);
        let x = V([0., 0., 1.]);
        Geometry {
            range_km: l.range_km,
            elevation_deg: l.elevation_deg,
            pointing: Some(Pointing {
                los,
                spacecraft: self.axes,
                ground: Triad([x, z.cross(x), z]),
                relative_tilt_deg: None,
            }),
        }
    }
    pub fn service(&self, end: f64) -> PassService {
        let c = Contact {
            starts_at_s: self.hold[0],
            ends_at_s: end,
        };
        solve(
            &self.radio,
            c,
            Controls {
                max_step_s: 10.,
                time_tolerance_s: 0.001,
            },
            self.policy,
            &[self.clock],
            |t| Ok::<_, ()>(self.geometry(t)),
        )
        .unwrap()
    }
}
