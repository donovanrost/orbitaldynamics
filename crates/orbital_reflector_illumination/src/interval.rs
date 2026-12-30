//! Conservative interval bounds for the Earth J2 reference sampler.
//! Distances are km, time seconds, angular speeds radians/s except the payload rate.
pub mod screen;
use crate::{dot, norm, scale, sub, V};
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Class {
    Excluded,
    Interior,
    Unknown,
    InteriorWithHistory,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Reason {
    None,
    Elevation,
    Daylight,
    Shadow,
    Incidence,
    Size,
    Tracking,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Run {
    pub end_sixteenth: u8,
    pub class: Class,
    pub reason: Reason,
}
#[derive(Clone, Copy, Debug)]
pub struct Site {
    pub up: V,
    pub diameter_m_per_km: f64,
    pub min_elevation_sine: f64,
    pub max_sun_sine: f64,
    pub min_incidence_cosine: f64,
    pub dimension_m: f64,
    pub max_rate_deg_s: f64,
    pub ground_km: V,
}
impl Site {
    fn values(self) -> [f64; 12] {
        let [x, y, z] = self.up;
        let [a, b, c] = self.ground_km;
        [
            x,
            y,
            z,
            self.diameter_m_per_km,
            self.min_elevation_sine,
            self.max_sun_sine,
            self.min_incidence_cosine,
            self.dimension_m,
            self.max_rate_deg_s,
            a,
            b,
            c,
        ]
    }
}
pub struct Segment {
    pub start_km: V,
    pub velocity_km_s: V,
    pub end_km: V,
    pub sun_unit: V,
    pub angle_rad: f64,
    pub duration_s: f64,
    pub omega_rad_s: f64,
    pub sun_rate_rad_s: f64,
    pub acceleration_km_s2: f64,
    pub radius_km: f64,
    pub lookback_s: f64,
    pub history_error_km: Option<f64>,
}
const UNKNOWN: u8 = 2;
const EXCLUDED: u8 = 0;
const INTERIOR: u8 = 1; // Starts once the lookback lies on this anchor.
const INTERIOR_WITH_HISTORY: u8 = 3;
const PAD: f64 = 1e-10;

#[derive(Clone)]
pub struct Block {
    history_error: Option<f64>,
    velocity: V,
    environment_half_span: f64,
    start: V,
    end: V,
    mid: V,
    error: f64,
    reach: f64,
    speed: f64,
    sun: V,
    angle: f64,
    duration: f64,
    omega: f64,
    sun_rate: f64,
    radius: f64,
    lookback: f64,
}

impl Block {
    fn new(b: [f64; 19]) -> Option<Self> {
        let [x, y, z, vx, vy, vz, ex, ey, ez, sx, sy, sz, angle, h, omega, sun_rate, acc, radius, lookback] =
            b;
        let p = [x, y, z];
        let v = [vx, vy, vz];
        let speed = norm(v);
        if h <= 0.
            || h > 60.
            || omega < 0.
            || sun_rate < 0.
            || acc <= 0.
            || radius <= 0.
            || lookback <= 0.
            || norm(p) - h * (speed + h * acc) <= radius + 1e-6
            || (norm([sx, sy, sz]) - 1.).abs() > 1e-12
        {
            return None;
        }
        let end = sub(p, scale(v, -h));
        let mid = sub(p, scale(v, -h / 2.));
        // A partial RK4 step stays within A*t²/2 of the straight line.
        // Include the independently integrated right-hand anchor.
        let error = (acc * h * h / 2.).max(norm(sub(end, [ex, ey, ez]))) + 1e-6;
        Some(Self {
            history_error: None,
            velocity: v,
            environment_half_span: h / 2.,
            start: p,
            end,
            mid,
            error,
            reach: speed * h / 2. + error,
            speed,
            sun: [sx, sy, sz],
            angle,
            duration: h,
            omega,
            sun_rate,
            radius,
            lookback,
        })
    }

    // Keep the original anchor residual and environment bounds when bisecting.
    // Changing the origin of the linear segment must never reset its error.
    fn slice(&self, u: f64, v: f64) -> Self {
        let mut child = self.clone();
        child.start = sub(self.start, scale(self.velocity, -u));
        child.end = sub(self.start, scale(self.velocity, -v));
        child.mid = sub(self.start, scale(self.velocity, -(u + v) / 2.));
        child.duration = v - u;
        child.reach = self.speed * child.duration / 2. + self.error;
        child
    }

    fn runs(&self, site: [f64; 12], first: u8, last: u8, out: &mut Vec<[u8; 3]>) {
        let u = self.duration * f64::from(first) / 16.;
        let v = self.duration * f64::from(last) / 16.;
        let mut decision = self.slice(u, v).classify(site);
        if decision[0] == INTERIOR && first != 0 {
            // Recheck the longer interval so both normals used in the tracking
            // secant have the same range and bisector lower bounds.
            let extended = self.slice((u - self.lookback).max(0.), v);
            if extended.classify(site)[0] != INTERIOR {
                decision = [UNKNOWN, 8];
            }
        }
        if decision[0] == INTERIOR && u < self.lookback {
            if let Some(history_error) = self.history_error {
                // One line now covers both sides of the join. Its negative-time
                // deviation includes the previous anchor and velocity mismatch.
                let mut both = self.slice(u - self.lookback, v);
                both.environment_half_span += self.lookback;
                both.error = both.error.max(history_error);
                both.reach = both.speed * both.duration / 2. + both.error;
                if both.classify(site)[0] == INTERIOR {
                    decision = [INTERIOR_WITH_HISTORY, 0];
                }
            }
        }
        if decision[0] == UNKNOWN && last - first > 1 && v - u > 2. {
            let mid = first + (last - first) / 2;
            self.runs(site, first, mid, out);
            self.runs(site, mid, last, out);
        } else if let Some(prev) = out.last_mut().filter(|p| p[1..] == decision) {
            prev[0] = last;
        } else {
            out.push([last, decision[0], decision[1]]);
        }
    }

    fn classify(&self, s: [f64; 12]) -> [u8; 2] {
        let [ux, uy, uz, slope, min_el, max_sun, min_cos, dimension, max_rate, gx, gy, gz] = s;
        let (up, ground) = if self.angle == 0. {
            ([ux, uy, uz], [gx, gy, gz])
        } else {
            let (sn, cs) = self.angle.sin_cos();
            (
                [cs * ux - sn * uy, sn * ux + cs * uy, uz],
                [cs * gx - sn * gy, sn * gx + cs * gy, gz],
            )
        };
        if (norm(up) - 1.).abs() > 1e-12
            || slope <= 0.
            || min_el < 0.
            || min_el > 1.
            || max_sun.abs() > 1.
            || !(0.0..=1.).contains(&min_cos)
            || dimension <= 0.
            || max_rate <= 0.
        {
            return [UNKNOWN, 0];
        }
        let du = self.omega * self.environment_half_span + PAD;
        let ds = self.sun_rate * self.environment_half_span + PAD;
        let ground_radius = norm(ground);
        // Origin displacement under a rotation is bounded by its radius times
        // the angular displacement. Its projection on the co-rotating normal is invariant.
        let offset = dot(ground, up);
        let ray = sub(ground, self.mid);
        let r = norm(ray);
        let dr = self.reach + ground_radius * du;
        let ray0 = sub(ground, self.start);
        let ray1 = sub(ground, self.end);
        let displacement = sub(self.end, self.start);
        let length_squared = dot(displacement, displacement);
        let fraction = if length_squared > 0. {
            (dot(ray0, displacement) / length_squared).clamp(0., 1.)
        } else {
            0.
        };
        let transverse_error = self.error + ground_radius * du;
        let lo = norm(sub(ray0, scale(displacement, fraction))) - transverse_error;
        let hi = norm(ray0).max(norm(ray1)) + transverse_error;
        if lo <= 1e-6 {
            return [UNKNOWN, 0];
        }
        let d = scale(ray, 1. / r);
        // Keep the along-track line for the tangent-plane projection. Only
        // curvature and Earth rotation enter the uncertainty in that projection.
        let a = dot(self.start, up) - offset;
        let b = dot(self.end, up) - offset;
        let dp = self.error + (norm(self.mid) + self.reach) * du;
        let el_lo = ((a.min(b) - dp) / hi).max(0.);
        let el_hi = ((a.max(b) + dp) / lo).max(0.);
        let daylight = dot(up, self.sun);
        let axial = dot(self.mid, self.sun);
        let perp = norm(sub(self.mid, scale(self.sun, axial)));
        let shadow = axial.max(perp - self.radius);
        let shadow_pad = self.reach + norm(self.mid) * ds + 1e-6;
        let dot0 = dot(d, self.sun);
        let delta = dr / lo + ds + PAD;
        let cos_lo = ((1. + dot0 - delta).max(0.) / 2.).sqrt();
        // min chooses the conservative upper bound for an unordered value.
        let upper = (1. + dot0 + delta).min(2.);
        let cos_hi = (upper.max(0.) / 2.).sqrt();
        // Each tuple bounds a signed pass margin, with outward slack in its units.
        let margins = [
            (el_lo - min_el, el_hi - min_el, PAD),
            (
                max_sun - daylight - du - ds,
                max_sun - daylight + du + ds,
                PAD,
            ),
            (shadow - shadow_pad, shadow + shadow_pad, 1e-6),
            (cos_lo - min_cos, cos_hi - min_cos, PAD),
            (
                0.05 * slope * lo - dimension,
                0.05 * slope * hi - dimension,
                // The event search also requires the ratio margin to clear
                // its 1e-12 zero tolerance, including for very large beams.
                1e-6 + slope * hi * 1e-12,
            ),
        ];
        let mut unresolved = 0;
        for (i, (low, high, pad)) in margins.into_iter().enumerate() {
            if high < -pad {
                return [EXCLUDED, (i + 1) as u8];
            }
            if low.partial_cmp(&pad) != Some(std::cmp::Ordering::Greater) && unresolved == 0 {
                unresolved = (i + 1) as u8;
            }
        }
        if unresolved != 0 {
            return [UNKNOWN, unresolved];
        }
        // For t and t-L on this anchor the Taylor residual contributes twice.
        // For nonzero vectors, |unit(x)-unit(y)| <= |x-y|/min(|x|,|y|).
        // The bisector's unnormalized norm is 2*cos(incidence).
        let l = self.lookback;
        let motion = (self.speed + ground_radius * self.omega) * l + 2. * self.error;
        let chord = (motion / lo + self.sun_rate * l + PAD) / (2. * cos_lo);
        let rate = 2. * (chord / 2.).min(1.).asin().to_degrees() / l;
        if l >= self.duration
            || (rate + 1e-7).partial_cmp(&max_rate) != Some(std::cmp::Ordering::Less)
        {
            [UNKNOWN, 8]
        } else {
            [INTERIOR, 0]
        } // only [start+lookback, end]
    }
}

impl Block {
    pub fn prepare(s: Segment) -> Option<Self> {
        let [x, y, z] = s.start_km;
        let [u, v, w] = s.velocity_km_s;
        let [a, b, c] = s.end_km;
        let [i, j, k] = s.sun_unit;
        let values = [
            x,
            y,
            z,
            u,
            v,
            w,
            a,
            b,
            c,
            i,
            j,
            k,
            s.angle_rad,
            s.duration_s,
            s.omega_rad_s,
            s.sun_rate_rad_s,
            s.acceleration_km_s2,
            s.radius_km,
            s.lookback_s,
        ];
        if !values.iter().all(|v| v.is_finite())
            || s.history_error_km.is_some_and(|e| !e.is_finite() || e < 0.)
        {
            return None;
        }
        let mut block = Self::new(values)?;
        block.history_error = s.history_error_km;
        Some(block)
    }
    /// Emit ordered runs. A rejected block leaves the full interval unknown.
    pub fn classify_site(block: Option<&Self>, site: Site, mut emit: impl FnMut(Run)) {
        let mut runs = Vec::with_capacity(16);
        match block {
            Some(b) => b.runs(site.values(), 0, 16, &mut runs),
            None => runs.push([16, UNKNOWN, 0]),
        }
        for [end_sixteenth, class, reason] in runs {
            emit(Run {
                end_sixteenth,
                class: match class {
                    INTERIOR => Class::Interior,
                    EXCLUDED => Class::Excluded,
                    INTERIOR_WITH_HISTORY => Class::InteriorWithHistory,
                    _ => Class::Unknown,
                },
                reason: match reason {
                    1 => Reason::Elevation,
                    2 => Reason::Daylight,
                    3 => Reason::Shadow,
                    4 => Reason::Incidence,
                    5 => Reason::Size,
                    8 => Reason::Tracking,
                    _ => Reason::None,
                },
            })
        }
    }
}
#[cfg(test)]
mod tests {
    use super::*;

    // Overhead, stationary, sun perpendicular to the spacecraft radius.
    fn inputs() -> ([f64; 19], [f64; 12]) {
        (
            [
                7000., 0., 0., 0., 0., 0., 7000., 0., 0., 0., 1., 0., 0., 30., 0., 0., 0.01, 6378.,
                1.,
            ],
            [1., 0., 0., 10., 0.1, 0.2, 0.5, 1., 10., 6378., 0., 0.],
        )
    }

    #[test]
    fn retains_a_high_latitude_pass_below_the_old_spherical_horizon() {
        for height in [-0.5, 0., 9.] {
            let (mut block, mut site) = inputs();
            let phi = 78_f64.to_radians();
            let (sin, cos) = phi.sin_cos();
            let e2 = 0.0066943799901413165;
            let n = 6378.137 / (1. - e2 * sin * sin).sqrt();
            let ground = [(n + height) * cos, 0., (n * (1. - e2) + height) * sin];
            let up = [cos, 0., sin];
            // A nearly tangent ray with a 7 km positive vertical component.
            let p = [ground[0] + 7. * cos, 3000., ground[2] + 7. * sin];
            assert!(dot(p, up) < block[17]);
            block[..3].copy_from_slice(&p);
            block[6..9].copy_from_slice(&p);
            site[..3].copy_from_slice(&up);
            site[9..].copy_from_slice(&ground);
            site[4] = 0.001;
            site[5] = 1.;
            site[6] = 0.;
            let result = Block::new(block).unwrap().classify(site);
            assert_ne!(result, [EXCLUDED, 1]);
        }
    }

    #[test]
    fn requires_all_margins_and_a_known_tracking_history() {
        let (mut block, mut site) = inputs();
        assert_eq!(Block::new(block).unwrap().classify(site), [INTERIOR, 0]);
        site[5] = 0.;
        assert_eq!(Block::new(block).unwrap().classify(site), [UNKNOWN, 2]);
        site[5] = -0.1;
        assert_eq!(Block::new(block).unwrap().classify(site), [EXCLUDED, 2]);
        site[5] = 0.2;
        block[18] = 30.;
        assert_eq!(Block::new(block).unwrap().classify(site), [UNKNOWN, 8]);
    }

    #[test]
    fn across_anchor_tracking_requires_a_bounded_prior_segment() {
        let (block, site) = inputs();
        let mut model = Block::new(block).unwrap();
        for (history, expected) in [
            (None, INTERIOR),
            (Some(5.), INTERIOR_WITH_HISTORY),
            (Some(900.), INTERIOR),
        ] {
            model.history_error = history;
            let mut runs = Vec::new();
            model.runs(site, 0, 16, &mut runs);
            assert_eq!(runs, vec![[16, expected, 0]]);
        }
    }

    #[test]
    fn retains_two_crossings_and_a_grazing_peak_with_same_sign_endpoints() {
        for height in [-0.5, 0., 9.] {
            let (mut block, mut site) = inputs();
            site[9] += height;
            block[1] = -111.;
            block[4] = 7.4;
            block[7] = 111.;
            block[16] = 0.000001;
            let model = Block::new(block).unwrap();
            site[4] = 0.994;
            let mut runs = Vec::new();
            model.runs(site, 0, 16, &mut runs);
            assert_eq!(runs.first().unwrap()[1], EXCLUDED);
            assert_eq!(runs.last().unwrap()[1], EXCLUDED);
            assert!(runs.iter().any(|r| r[1] == INTERIOR));
            assert!(runs.iter().any(|r| r[1] == UNKNOWN));
            // Translate the classifier's diameter slope and sine threshold to
            // the point evaluator's half-slope and elevation in degrees.
            let constants = crate::Optics {
                up: [1., 0., 0.],
                ground_km: [site[9], 0., 0.],
                radius_km: block[17],
                diameter_factor: site[3] / 2000.,
                flux_w_m2: 1e5,
                area_m2: 1.,
                reflectivity: 1.,
                transmission: 1.,
                min_elevation_deg: crate::degrees(site[4].asin()),
                solar_half_deg: 0.25,
                bias_slope: 0.,
            };
            let mut first = 0;
            for [last, class, _] in runs {
                assert!(last > first);
                for i in 0..=100 {
                    let t = (first as f64 + (last - first) as f64 * i as f64 / 100.) * 30. / 16.;
                    let y = -111. + 7.4 * t;
                    let geometry = constants.geometry([7000., y, 0.], [0., 1., 0.]).unwrap();
                    if class == EXCLUDED {
                        assert!(geometry.elevation_margin_deg < 0.);
                    }
                    if class == INTERIOR {
                        assert!(
                            geometry.elevation_margin_deg > 0.
                                && geometry.irradiance_w_m2 > 0.
                                && geometry.shadow_km >= 0.
                        );
                    }
                }
                first = last;
            }
            assert_eq!(first, 16);
            site[4] = 1.;
            let mut tangent = Vec::new();
            model.runs(site, 0, 16, &mut tangent);
            assert!(tangent.iter().any(|r| r[1] == UNKNOWN));
            assert!(tangent.iter().all(|r| r[1] != INTERIOR));
        }
    }

    #[test]
    fn a_displaced_right_anchor_enlarges_the_whole_interval_bound() {
        let (mut block, site) = inputs();
        block[6] = 6000.;
        assert_eq!(Block::new(block).unwrap().classify(site), [UNKNOWN, 0]);
        block[0] = 6378.;
        assert!(Block::new(block).is_none());
    }
}
