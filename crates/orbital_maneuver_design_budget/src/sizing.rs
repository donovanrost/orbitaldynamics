use super::{Cost, G0_M_S2, Margin, Measure, OperatingPoint};

// The order and strict switches are part of ground budget replay.
fn propellant(mass_kg: f64, dv: f64, exhaust: f64) -> f64 {
    let x = dv / exhaust;
    if x < 1e-4 {
        mass_kg * x * (1. - x * (0.5 - x * (1. / 6. - x / 24.)))
    } else {
        mass_kg * (1. - (-x).exp())
    }
}

fn capacity(usable_kg: f64, floor_kg: f64, exhaust: f64) -> f64 {
    let x = usable_kg / floor_kg;
    if x < 1e-4 {
        exhaust * x * (1. - x * (0.5 - x * (1. / 3. - x / 4.)))
    } else {
        exhaust * (1. + x).ln()
    }
}

fn nonnegative(x: f64) -> bool {
    x.is_finite() && x >= 0.
}

/// Required propellant in kg for nonnegative delta-v and positive exhaust speed (m/s).
pub fn propellant_kg(mass_kg: f64, dv_m_s: f64, exhaust_m_s: f64) -> Option<f64> {
    (nonnegative(mass_kg)
        && nonnegative(dv_m_s)
        && nonnegative(exhaust_m_s)
        && exhaust_m_s > 0.
        && (dv_m_s / exhaust_m_s).is_finite())
    .then(|| propellant(mass_kg, dv_m_s, exhaust_m_s))
}

/// Remaining delta-v in m/s above a positive mass floor.
pub fn capacity_m_s(usable_kg: f64, floor_kg: f64, exhaust_m_s: f64) -> Option<f64> {
    (nonnegative(usable_kg)
        && nonnegative(floor_kg)
        && floor_kg > 0.
        && nonnegative(exhaust_m_s)
        && exhaust_m_s > 0.)
        .then(|| capacity(usable_kg, floor_kg, exhaust_m_s))
        .filter(|v| v.is_finite())
}

/// Missing nominal delta-v after protecting the propellant margin.
/// A mass-only demand reports the capacity of the missing kg above the floor.
pub fn shortfall_m_s(
    dv_m_s: f64,
    usable_kg: f64,
    floor_kg: f64,
    exhaust_m_s: f64,
    fraction: f64,
    missing_kg: f64,
) -> Option<f64> {
    if floor_kg <= 0.
        || ![dv_m_s, usable_kg, fraction, missing_kg]
            .into_iter()
            .all(nonnegative)
    {
        return None;
    }
    if dv_m_s > 0. {
        let available = usable_kg / (1. + fraction);
        let held = floor_kg + (usable_kg - available);
        Some((dv_m_s - capacity_m_s(available, held, exhaust_m_s)?).max(0.))
    } else {
        capacity_m_s(missing_kg, floor_kg, exhaust_m_s)
    }
}

pub(crate) struct Sizing {
    pub base: f64,
    pub total: f64,
    pub required: f64,
    pub margin_kg: f64,
    pub fraction: f64,
    pub duration: f64,
}

pub(crate) fn size(cost: Cost, point: OperatingPoint, mass: f64) -> Option<Sizing> {
    let flow = point.mass_flow_kg_s();
    let exhaust = point.isp_s() * G0_M_S2;
    let (base, total, nominal, fraction) = match cost {
        Cost::Finite {
            delta_v_m_s: dv,
            duration_s,
            ..
        } => {
            let required = duration_s * flow;
            return (nonnegative(dv) && duration_s > 0. && nonnegative(required)).then_some(
                Sizing {
                    base: dv,
                    total: dv,
                    required,
                    margin_kg: 0.,
                    fraction: 0.,
                    duration: duration_s,
                },
            );
        }
        Cost::Impulse {
            delta_v_m_s: dv, ..
        } => (dv, dv, propellant_kg(mass, dv, exhaust)?, 0.),
        Cost::Allocation { measure, margin } => {
            let (a, b) = match measure {
                Measure::DeltaV(v) | Measure::Propellant(v) => (v, 1.),
                Measure::Repeated { count, each_m_s } if count.fract() == 0. => (count, each_m_s),
                Measure::Rate {
                    m_s_per_year,
                    years,
                } => (m_s_per_year, years),
                _ => return None,
            };
            if !nonnegative(a) || !nonnegative(b) {
                return None;
            }
            let base = a * b;
            let kg = matches!(measure, Measure::Propellant(_));
            let (total, fraction) = match margin {
                Margin::None => (base, 0.),
                Margin::CountFactor(f)
                    if matches!(measure, Measure::Repeated { .. }) && f >= 1. =>
                {
                    (base * f, 0.)
                }
                Margin::DeltaVFraction(f) if !kg && nonnegative(f) => (base * (1. + f), 0.),
                Margin::PropellantFraction(f) if nonnegative(f) => (base, f),
                _ => return None,
            };
            if kg {
                (0., 0., base, fraction)
            } else {
                (base, total, propellant_kg(mass, total, exhaust)?, fraction)
            }
        }
    };
    let margin_kg = nominal * fraction;
    let required = nominal + margin_kg;
    let duration = required / flow;
    nonnegative(duration).then_some(Sizing {
        base,
        total,
        required,
        margin_kg,
        fraction,
        duration,
    })
}
