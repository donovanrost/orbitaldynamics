//! Size globally ranked orbit members on explicitly supplied frame samples.
use crate::{dot, overlap, sub, Optics, V};
use orbital_trajectory::{
    ephemeris::{Ephemeris, Epoch},
    reference_arc::ReferenceArc,
};
pub struct FrameSample {
    pub time_s: f64,
    pub fixed_sun_unit: V,
    pub inertial_to_fixed: [V; 3],
}
/// Use centered, unit-area optics. Reflector sizes scale the beam by area.
pub struct Target {
    pub optics: Optics,
    pub max_incidence_deg: f64,
    pub max_sun_deg: f64,
    pub radius_km: f64,
    pub required_w_m2: f64,
}
#[derive(Debug)]
pub struct Sample {
    /// One-based rank, or zero if no prefix meets the threshold.
    pub prefix: usize,
    pub brightest_count: usize,
    pub contributors: usize,
    pub total_w_m2: f64,
    pub oversized: usize,
    pub marginal: bool,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SizingError {
    Input,
    Position,
    Geometry,
    Overflow,
}

impl core::fmt::Display for SizingError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Input => f.write_str("invalid sizing input"),
            Self::Position => f.write_str("invalid sizing position"),
            Self::Geometry => f.write_str("invalid sizing geometry"),
            Self::Overflow => f.write_str("sizing arithmetic overflow"),
        }
    }
}

impl core::error::Error for SizingError {}

/// Rank the members at each frame for every requested reflector size.
///
/// Supply finite frame times on the bound arcs' clock, unit fixed-frame Sun
/// directions, and matching inertial-to-fixed rotations. Both the body and
/// target radii and the optical diameter factor must be positive. The caller
/// is responsible for these preconditions, which are not all checked here.
pub fn size(
    members: &[ReferenceArc<'_>],
    frames: &[FrameSample],
    site: &Target,
    sizes: &[f64],
) -> Result<Vec<Vec<Sample>>, SizingError> {
    let c = site.optics;
    let up = c.up;
    let origin = c.ground_km;
    let sine = c.min_elevation_deg.to_radians().sin();
    if members.is_empty()
        || frames.is_empty()
        || !c.finite()
        || ![
            site.max_incidence_deg,
            site.max_sun_deg,
            site.radius_km,
            site.required_w_m2,
        ]
        .iter()
        .all(|x| x.is_finite())
        || sizes.is_empty()
        || sizes.iter().any(|x| !x.is_finite() || *x <= 0.)
        || site.required_w_m2 <= 0.
    {
        return Err(SizingError::Input);
    }
    let mut beams = Vec::new();
    let mut powers = Vec::new();
    let mut output = Vec::with_capacity(frames.len());
    for f in frames {
        beams.clear();
        let sun = f.fixed_sun_unit;
        if !sun
            .iter()
            .chain(f.inertial_to_fixed.iter().flatten())
            .all(|x| x.is_finite())
        {
            return Err(SizingError::Input);
        }
        for (i, arc) in members.iter().enumerate() {
            let p = Epoch::native(f.time_s)
                .and_then(|at| arc.position_at(at))
                .map_err(|_| SizingError::Position)?
                .position_km;
            let fixed = f.inertial_to_fixed.map(|row| dot(row, p));
            let d = sub(fixed, origin);
            let h = dot(d, up);
            // Leave near-boundary comparisons to the shared angular test.
            if h < -1e-8 || h * h < (sine * sine - 1e-13) * dot(d, d) {
                continue;
            }
            let g = c.geometry(fixed, sun).ok_or(SizingError::Geometry)?;
            if g.elevation_margin_deg >= 0.
                && g.horizon_margin_deg > 0.
                && g.target_sun_deg <= site.max_sun_deg
                && g.normal_margin >= 0.
                && g.shadow_km >= 0.
                && g.incidence_deg <= site.max_incidence_deg
            {
                let value = g.irradiance_w_m2
                    * overlap::fraction(
                        site.radius_km * g.ground_cosine,
                        site.radius_km,
                        g.diameter_m / 2000.,
                        0.,
                    );
                beams.push((i + 1, value, 0.05 * g.diameter_m));
            }
        }
        let mut samples = Vec::with_capacity(sizes.len());
        for &size in sizes {
            powers.clear();
            let mut sum = 0.;
            let mut prefix = 0;
            let mut marginal = false;
            let target = site.required_w_m2;
            for &(rank, value, limit) in &beams {
                if size > limit {
                    continue;
                }
                let power = value * size * size;
                powers.push(power);
                sum += power;
                if (sum - target).abs() <= 1e-12 * target {
                    marginal = true;
                }
                if prefix == 0 && sum - target > 1e-12 * target {
                    prefix = rank;
                }
            }
            let mut count = 0;
            if prefix != 0 {
                powers.sort_unstable_by(|a, b| b.total_cmp(a));
                let mut bright = 0.;
                for power in &powers {
                    count += 1;
                    bright += power;
                    if (bright - target).abs() <= 1e-12 * target {
                        marginal = true;
                    }
                    if bright - target > 1e-12 * target {
                        break;
                    }
                }
            }
            if !sum.is_finite() {
                return Err(SizingError::Overflow);
            }
            samples.push(Sample {
                prefix,
                brightest_count: count,
                contributors: powers.len(),
                total_w_m2: sum,
                oversized: beams.len() - powers.len(),
                marginal,
            });
        }
        output.push(samples);
    }
    Ok(output)
}
