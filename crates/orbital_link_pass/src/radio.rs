//! Vacuum downlink with analytic power gains and fixed receiver temperature.
use crate::transmission::positive;
use orbital_foundation_rotation::{UnitQuaternion, Vector3};
use std::f64::consts::PI;
const RAD: f64 = PI / 180.;

#[derive(Debug, Clone, Copy)]
pub enum Pattern {
    Isotropic {
        gain_dbi: f64,
    },
    /// Power proportional to cos(theta)^exponent in the forward hemisphere.
    Cosine {
        peak_dbi: f64,
        exponent: f64,
        floor_dbi: f64,
    },
    /// Full width at 3 dB below peak.
    Gaussian {
        peak_dbi: f64,
        width_deg: f64,
        floor_dbi: f64,
    },
}

impl Pattern {
    fn valid(self) -> bool {
        match self {
            Self::Isotropic { gain_dbi } => gain_dbi.is_finite(),
            Self::Cosine {
                peak_dbi,
                exponent: scale,
                floor_dbi,
            }
            | Self::Gaussian {
                peak_dbi,
                width_deg: scale,
                floor_dbi,
            } => {
                peak_dbi.is_finite()
                    && positive(scale)
                    && floor_dbi.is_finite()
                    && floor_dbi <= peak_dbi
            }
        }
    }
    fn gain(self, [x, y, z]: [f64; 3]) -> f64 {
        let theta = || (x * x + y * y).sqrt().atan2(z);
        match self {
            Self::Isotropic { gain_dbi } => gain_dbi,
            Self::Cosine {
                peak_dbi,
                exponent,
                floor_dbi,
            } => {
                let scale = 10. * exponent;
                if z <= 0. {
                    return floor_dbi;
                }
                let gain = if z > 0.999999 {
                    let angle = theta();
                    let log_cos = if angle < 0.01 {
                        let t = (angle / 2.).tan();
                        -2. * (t * t).atanh()
                    } else {
                        angle.cos().ln()
                    };
                    peak_dbi + scale * log_cos / 10_f64.ln()
                } else {
                    peak_dbi + scale * z.log10()
                };
                floor_dbi.max(gain)
            }
            Self::Gaussian {
                peak_dbi,
                width_deg,
                floor_dbi,
            } => {
                let r = theta() / RAD / width_deg;
                floor_dbi.max(peak_dbi - 12. * r * r)
            }
        }
    }
}

/// Right-handed antenna frame rows in the common frame. +X is the polarization
/// reference and +Z is boresight. The caller supplies orthonormal axes.
#[derive(Debug, Clone, Copy)]
pub struct Triad(pub [Vector3; 3]);
impl Triad {
    /// Active parent-to-antenna rotation. Rotate basis vectors back into parent.
    pub fn from_rotation(q: UnitQuaternion) -> Self {
        Self(
            [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]]
                .map(|axis| q.conjugate().rotate(Vector3(axis))),
        )
    }
    fn direction(self, v: Vector3) -> [f64; 3] {
        self.0.map(|a| a.dot(v))
    }
}

#[derive(Debug, Clone, Copy)]
pub struct Pointing {
    /// Spacecraft to station, unit length in the same frame as both triads.
    pub los: Vector3,
    pub spacecraft: Triad,
    pub ground: Triad,
    /// Wave minus receiver about propagation. None projects the +X references.
    pub relative_tilt_deg: Option<f64>,
}
#[derive(Debug, Clone, Copy)]
pub struct Geometry {
    pub range_km: f64,
    pub elevation_deg: f64,
    /// May be omitted below the mask.
    pub pointing: Option<Pointing>,
}
#[derive(Debug, Clone, Copy)]
pub struct Terminal {
    pub pattern: Pattern,
    /// Signed minor/major ratio along propagation, +1 RHCP, -1 LHCP.
    pub polarization: f64,
}
#[derive(Debug, Clone, Copy)]
pub struct Radio {
    pub spacecraft: Terminal,
    pub ground: Terminal,
    pub frequency_hz: f64,
    pub transmit_power_w: f64,
    pub line_loss_db: f64,
    pub system_temperature_k: f64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RadioError {
    Configuration,
    RangeOrElevation,
    MissingPointing,
    LineOfSight,
    Tilt,
    UndefinedMajorAxis,
    Arithmetic,
}

impl core::fmt::Display for RadioError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Configuration => f.write_str("invalid radio configuration"),
            Self::RangeOrElevation => f.write_str("invalid range or elevation"),
            Self::MissingPointing => f.write_str("missing pointing data"),
            Self::LineOfSight => f.write_str("invalid line of sight"),
            Self::Tilt => f.write_str("invalid tilt"),
            Self::UndefinedMajorAxis => f.write_str("undefined major axis"),
            Self::Arithmetic => f.write_str("radio arithmetic failed"),
        }
    }
}

impl core::error::Error for RadioError {}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Reception {
    Masked,
    PolarizationNull,
    Cn0DbHz(f64),
}

fn tilt(p: Pointing, a: f64, b: f64) -> Result<f64, RadioError> {
    if let Some(d) = p.relative_tilt_deg {
        return if d.is_finite() {
            Ok(d)
        } else {
            Err(RadioError::Tilt)
        };
    }
    if a.abs() == 1. || b.abs() == 1. {
        return Ok(0.);
    }
    let u = p.los.cross(p.ground.0[0]);
    let v = p.los.cross(p.spacecraft.0[0]);
    if u.dot(u).min(v.dot(v)) <= f64::EPSILON {
        return Err(RadioError::UndefinedMajorAxis);
    }
    Ok(p.los.dot(u.cross(v)).atan2(u.dot(v)) / RAD)
}

fn coupling(a: f64, b: f64, tilt: f64) -> f64 {
    let denominator = (1. + a * a) * (1. + b * b);
    let best = ((1. + a * b) * (1. + a * b) / denominator).min(1.);
    let worst = ((a + b) * (a + b) / denominator).min(1.);
    if best == worst {
        return best;
    }
    // Reduce about the nearest axis so exact nulls stay zero.
    let angle = (tilt % 180.).abs();
    let acute = angle.min(180. - angle);
    let (c, s) = if acute <= 45. {
        let r = acute * RAD;
        (r.cos(), r.sin())
    } else {
        let r = (90. - acute) * RAD;
        (r.sin(), r.cos())
    };
    (best * c.powf(2.) + worst * s.powf(2.)).min(1.)
}

impl Radio {
    /// Evaluate C/N0 with no atmosphere. Use the same mask as the pass policy.
    pub fn sample(&self, g: Geometry, mask_deg: f64) -> Result<Reception, RadioError> {
        if !positive(self.frequency_hz)
            || !positive(self.transmit_power_w)
            || !positive(self.system_temperature_k)
            || !self.line_loss_db.is_finite()
            || self.line_loss_db < 0.
            || !(0. ..=90.).contains(&mask_deg)
            || [self.spacecraft, self.ground]
                .iter()
                .any(|t| !t.pattern.valid() || !(-1. ..=1.).contains(&t.polarization))
        {
            return Err(RadioError::Configuration);
        }
        if !positive(g.range_km) || !(-90. ..=90.).contains(&g.elevation_deg) {
            return Err(RadioError::RangeOrElevation);
        }
        if g.elevation_deg < mask_deg {
            return Ok(Reception::Masked);
        }
        let p = g.pointing.ok_or(RadioError::MissingPointing)?;
        let norm = p.los.dot(p.los);
        if !norm.is_finite() || (norm - 1.).abs() >= 1e-9 {
            return Err(RadioError::LineOfSight);
        }
        let (a, b) = (self.spacecraft.polarization, self.ground.polarization);
        let plf = coupling(a, b, tilt(p, a, b)?);
        if plf == 0. {
            return Ok(Reception::PolarizationNull);
        }
        let tx = p.spacecraft.direction(p.los);
        let rx = p.ground.direction(p.los.scale(-1.));
        if tx.iter().chain(&rx).any(|v| !v.is_finite()) {
            return Err(RadioError::Arithmetic);
        }
        let eirp = 10. * self.transmit_power_w.log10() + self.spacecraft.pattern.gain(tx);
        // Preserve RadioPath's sum of logs and subtraction order at equality.
        let path = 20.
            * ((4. * PI).log10() + (g.range_km * 1000.).log10() + self.frequency_hz.log10()
                - 299_792_458_f64.log10());
        let received = eirp + self.ground.pattern.gain(rx)
            - path
            - (self.line_loss_db + 0. + (-10. * plf.log10()));
        let cn0 = received - 10. * (1.380649e-23_f64.log10() + self.system_temperature_k.log10());
        if !cn0.is_finite() {
            return Err(RadioError::Arithmetic);
        }
        Ok(Reception::Cn0DbHz(cn0))
    }
}
