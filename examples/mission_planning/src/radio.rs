use super::{Input, orbit::los};
use crate::orbit::Orbit;
use orbital_attitude_slew::{DegPerSec, Transition, V};
use orbital_events_access::Site;
use orbital_link_pass::*;
pub struct Link<'a> {
    arc: &'a Orbit<'a>,
    station: Site,
    mount: Triad,
    controls: Controls,
    pub radio: Radio,
    pub clock: Clock,
    pub policy: Policy,
}
impl<'a> Link<'a> {
    pub fn new(p: &Input, arc: &'a Orbit<'a>, station: Site, mount: Triad) -> Self {
        let terminal = |pattern: &[f64]| Terminal {
            pattern: Pattern::Gaussian {
                peak_dbi: pattern[0],
                width_deg: pattern[1],
                floor_dbi: pattern[2],
            },
            polarization: p["polarization"][0],
        };
        let radio = Radio {
            spacecraft: terminal(&p["tx_pattern"]),
            ground: terminal(&p["rx_pattern"]),
            frequency_hz: p["frequency_hz"][0],
            transmit_power_w: p["power_w"][0],
            line_loss_db: p["line_loss_db"][0],
            system_temperature_k: p["temperature_k"][0],
        };
        let clock = Transmission {
            threshold: Threshold::EsN0(p["es_n0_db"][0]),
            implementation_loss_db: p["implementation_loss_db"][0],
            modulation_loss_db: p["modulation_loss_db"][0],
            required_margin_db: p["margin_db"][0],
            net_bits_per_symbol: p["bits_per_symbol"][0],
            roll_off: p["roll_off"][0],
            allocated_bandwidth_hz: p["bandwidth_hz"][0],
        }
        .prepare(&p["clock_sps"])
        .unwrap()[0];
        Self {
            arc,
            station,
            mount,
            controls: Controls {
                max_step_s: p["link_step_s"][0],
                time_tolerance_s: p["link_tolerance_s"][0],
            },
            radio,
            clock,
            policy: Policy {
                minimum_elevation_deg: p["station_deg"][2],
                acquisition_s: p["acquisition_s"][0],
            },
        }
    }
    pub fn pass<'b>(&'b self, hold: [f64; 2], transition: &'b Transition) -> Pass<'b> {
        Pass {
            link: self,
            hold,
            transition,
        }
    }
}
pub struct Pass<'a> {
    link: &'a Link<'a>,
    hold: [f64; 2],
    transition: &'a Transition,
}
impl Pass<'_> {
    pub fn geometry(&self, t: f64) -> Geometry {
        assert!((self.hold[0]..=self.hold[1]).contains(&t));
        let sample = self.transition.at_epoch(t).unwrap();
        assert_eq!(sample.rate_inertial_deg_s, DegPerSec::ZERO);
        let attitude = sample.attitude;
        let l = self.link.arc.look(self.link.station, t).unwrap();
        let los = los(&l);
        let z = los.scale(-1.);
        let x = V([0., 0., 1.]);
        Geometry {
            range_km: l.range_km,
            elevation_deg: l.elevation_deg,
            pointing: Some(Pointing {
                los,
                spacecraft: Triad(self.link.mount.0.map(|v| attitude.rotate(v))),
                ground: Triad([x, z.cross(x), z]),
                relative_tilt_deg: None,
            }),
        }
    }
    pub fn service(&self, end: f64) -> PassService {
        self.observe(end, |_| {})
    }
    pub fn observe(&self, end: f64, mut probe: impl FnMut(f64)) -> PassService {
        let c = Contact {
            starts_at_s: self.hold[0],
            ends_at_s: end,
        };
        solve(
            &self.link.radio,
            c,
            self.link.controls,
            self.link.policy,
            &[self.link.clock],
            |t| {
                probe(t);
                Ok::<_, ()>(self.geometry(t))
            },
        )
        .unwrap()
    }
}
