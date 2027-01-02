use super::*;
#[derive(Debug, PartialEq)]
pub struct State {
    pub angle: f64,
    pub rate: f64,
    pub h: [f64; 4],
    pub applied: [f64; 4],
}
impl State {
    pub fn capture(m: sim::MeasuredNode) -> Self {
        let d = m.diagnostics.unwrap();
        let [w, x, y, z] = m.node.attitude.0;
        assert_eq!([x, y], [0.; 2]);
        assert_eq!(d.body_rate_rad_s.0[..2], [0.; 2]);
        Self {
            angle: 2. * z.atan2(w),
            rate: d.body_rate_rad_s.0[2],
            h: d.wheel_momentum_nms.try_into().unwrap(),
            applied: d.applied_wheel_nm.try_into().unwrap(),
        }
    }
}
fn udeg(x: f64) -> f64 {
    x.abs().to_degrees() * 1e6
}
impl Run {
    pub fn score(&self, name: Case) {
        let mut max = [0f64; 3];
        let mut peak = 0f64;
        let mut gaps = Vec::with_capacity(10);
        let mut first = None;
        let expected = include_bytes!("../truth.bin");
        for (k, s) in self.truth.iter().enumerate() {
            let row = self.trace.row(k);
            let [a, b, c, d] = s.applied;
            assert_eq!([a, b, s.h[0], s.h[1]], [0.; 4]);
            assert!(s.h.iter().all(|h| h.abs() < 0.2) && c.abs() <= 0.02 && d.abs() <= 0.02);
            assert!((5. * s.rate + s.h[2] + s.h[3]).abs() < 1e-12);
            if matches!(name, Case::Sim | Case::Nominal) {
                for (i, (x, y)) in [s.angle, s.rate]
                    .into_iter()
                    .chain(s.h)
                    .zip(recording::floats::<6>(expected, 336 + k * 48))
                    .enumerate()
                {
                    let delta = (x - y).abs();
                    if x.to_bits() != y.to_bits() {
                        first.get_or_insert((k, i, delta));
                    }
                    assert!(
                        delta <= [1e-12, 1e-14, 1e-14][i.min(2)],
                        "truth {k}:{i} {delta}"
                    );
                    max[i.min(2)] = max[i.min(2)].max(delta);
                }
            }
            let Some(next) = self.truth.get(k + 1) else {
                assert_eq!(row[0], 1);
                assert_eq!(row[49..113], [0; 64]);
                break;
            };
            if row[0] != 0 {
                assert_eq!(s.applied, [0.; 4]);
            }
            let dt = (self.packets[k + 1].now - self.packets[k].now) as f64 / 1e9;
            let acc = -(c + d) / 5.;
            let angle = |t: f64| s.angle + t * (s.rate + 0.5 * t * acc);
            assert!((next.angle - angle(dt)).abs() < 1e-12);
            assert!((next.rate - s.rate - acc * dt).abs() < 1e-14);
            for i in 0..4 {
                assert!((next.h[i] - s.h[i] - dt * s.applied[i]).abs() < 1e-15);
            }
            if (360..370).contains(&k) {
                if row[0] != 0 {
                    gaps.push(k)
                }
                peak = peak.max(udeg(s.angle)).max(udeg(angle(dt)));
                if acc != 0. {
                    peak = peak.max(udeg(angle((-s.rate / acc).clamp(0., dt))));
                }
            }
        }
        if matches!(name, Case::Sim | Case::Nominal) {
            eprintln!("{name:?}: first truth difference {first:?}, peak angle/rate/h {max:?}");
        }
        use shadow::Outcome::*;
        let [early, late] = self.trace.assessments.as_slice() else {
            panic!("missing assessment")
        };
        assert_eq!(early.decision.outcome, Defer);
        assert_eq!(
            late.decision.outcome,
            match name {
                Case::Expired | Case::Lapse => Inhibit,
                Case::Stale => Defer,
                _ => Execute,
            }
        );
        assert_eq!(
            late.coverage,
            match name {
                Case::Expired => 2,
                Case::Lapse => 1,
                _ => 0,
            }
        );
        for (k, a) in [(300, early), (360, late)] {
            let m = self.trace.estimates[k];
            if m.valid && m.sample == k as u64 * T {
                let [w, _, _, z] = m.value.attitude.0;
                assert!(udeg(self.truth[k].angle - 2. * z.atan2(w)) <= 50.);
            }
            assert_eq!(a.decision.clock.unwrap()[0], k as u64 * T);
        }
        if late.decision.outcome == Execute {
            assert_eq!(late.decision.clock.unwrap()[1], 360 * T);
            assert_eq!(
                recording::word(&late.frame, shadow::layout::DURATION),
                10 * T
            );
            assert!(self.packets[370].now >= 370 * T);
            let bound = 50_000 - late.decision.margins[3];
            assert!(peak <= bound as f64 && bound < 50_000);
            assert_eq!(
                gaps,
                if name == Case::Outage {
                    &[363, 364, 365][..]
                } else {
                    &[]
                }
            );
            eprintln!("{name:?}: peak {peak:.9} µdeg <= {bound}, inactive holds {gaps:?}");
        }
    }
    // Ground receives physical diagnostics separately from the decision stream.
    pub fn emit(&self) -> Vec<u8> {
        let mut b =
            Vec::with_capacity(4 + 105 * self.truth.len() + 2064 + self.trace.bytes.len() + 256);
        b.extend((self.truth.len() as u32).to_le_bytes());
        for (k, s) in self.truth.iter().enumerate() {
            let m = self.trace.estimates[k];
            let [w, _, _, z] = m.value.attitude.0;
            b.extend(self.packets[k].now.to_le_bytes());
            b.push(self.trace.row(k)[0]);
            for x in [s.angle, s.rate]
                .into_iter()
                .chain(s.h)
                .chain(s.applied)
                .chain([w, z])
            {
                b.extend(x.to_le_bytes());
            }
        }
        for a in &self.trace.assessments {
            b.extend(a.frame);
        }
        b.extend(&self.trace.bytes);
        b
    }
}
impl State {
    pub fn bits(&self) -> [u64; 10] {
        let [a, b, c, d] = self.h;
        let [i, j, k, l] = self.applied;
        [self.angle, self.rate, a, b, c, d, i, j, k, l].map(f64::to_bits)
    }
}
