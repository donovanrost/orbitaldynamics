//! One ordered budget per dirty CPU call. Only dense indices cross the boundary.
use orbital_maneuver_design_budget::{
    self as budget, Balance, Cost, Demand, Error, Failure, Margin, Measure, Mode, OperatingPoint,
    Pending, Unit, Vector3,
};
use rustler::{Encoder, Env, Term};

rustler::atoms! { ok, error, pending, limit, invalid_system, invalid_quantity, duplicate_plan_burn, stale_finite_plan }

#[derive(rustler::NifTaggedEnum)]
enum Input {
    Impulse(usize, f64, f64),
    Finite(usize, f64, f64, f64),
    Allocation(InputMeasure, InputMargin),
}
#[derive(rustler::NifTaggedEnum)]
enum InputMeasure {
    Dv(f64),
    Mass(f64),
    Count(f64, f64),
    Rate(f64, f64),
}
#[derive(rustler::NifTaggedEnum)]
enum InputMargin {
    None,
    CountFactor(f64),
    DeltaVFraction(f64),
    PropellantFraction(f64),
}
impl From<Input> for Cost {
    fn from(value: Input) -> Self {
        match value {
            Input::Impulse(key, before_kg, delta_v_m_s) => Self::Impulse {
                key,
                before_kg,
                delta_v_m_s,
            },
            Input::Finite(key, before_kg, delta_v_m_s, duration_s) => Self::Finite {
                key,
                before_kg,
                delta_v_m_s,
                duration_s,
            },
            Input::Allocation(measure, margin) => Self::Allocation {
                measure: match measure {
                    InputMeasure::Dv(v) => Measure::DeltaV(v),
                    InputMeasure::Mass(v) => Measure::Propellant(v),
                    InputMeasure::Count(count, each_m_s) => Measure::Repeated { count, each_m_s },
                    InputMeasure::Rate(m_s_per_year, years) => Measure::Rate {
                        m_s_per_year,
                        years,
                    },
                },
                margin: match margin {
                    InputMargin::None => Margin::None,
                    InputMargin::CountFactor(f) => Margin::CountFactor(f),
                    InputMargin::DeltaVFraction(f) => Margin::DeltaVFraction(f),
                    InputMargin::PropellantFraction(f) => Margin::PropellantFraction(f),
                },
            },
        }
    }
}

type Rating = (
    usize,
    f64,
    Option<f64>,
    Option<f64>,
    Option<f64>,
    Option<f64>,
);
type Point = (f64, f64, f64, (f64, f64, f64), Vec<Rating>);
type Row = (usize, usize, Option<f64>, Input);
type Guard = (usize, Option<usize>, Option<f64>);
fn mode((force, isp, flow, (x, y, z), units): Point) -> Option<Mode> {
    let point = OperatingPoint::checked(force, isp, flow, Vector3([x, y, z]), f64::sqrt)?;
    let units = units
        .into_iter()
        .map(
            |(
                index,
                thrust_n,
                minimum_impulse_ns,
                max_firing_s,
                qualified_impulse_ns,
                max_duty_fraction,
            )| Unit {
                index,
                thrust_n,
                minimum_impulse_ns,
                max_firing_s,
                qualified_impulse_ns,
                max_duty_fraction,
            },
        )
        .collect();
    Some(Mode { point, units })
}

#[rustler::nif(schedule = "DirtyCpu")]
fn budget(
    env: Env<'_>,
    masses: (f64, f64),
    points: Vec<Point>,
    inputs: Vec<Row>,
    terminal: Option<Guard>,
) -> Term<'_> {
    let Some(balance) = Balance::checked(masses.0, masses.1) else {
        return (error(), invalid_system()).encode(env);
    };
    let Some(modes) = points.into_iter().map(mode).collect::<Option<Vec<_>>>() else {
        return (error(), invalid_system()).encode(env);
    };
    let demands: Vec<_> = inputs
        .into_iter()
        .map(|(entry, mode, window_s, input)| Demand {
            entry,
            mode,
            window_s,
            cost: input.into(),
        })
        .collect();
    let terminal = terminal.map(|(entry, key, stale_mass_kg)| Pending {
        entry,
        key,
        stale_mass_kg,
    });
    let report = match budget::replay(balance, &modes, &demands, terminal) {
        Ok(report) => report,
        Err(Error::InvalidSystem) => return (error(), invalid_system()).encode(env),
        Err(Error::Pending(_)) => return pending().encode(env),
        Err(reason) => {
            let issue = match reason {
                Error::Duplicate(i) => (duplicate_plan_burn(), i),
                Error::Stale(i) => (stale_finite_plan(), i),
                Error::InvalidQuantity(i) => (invalid_quantity(), i),
                _ => unreachable!(),
            };
            return (error(), issue).encode(env);
        }
    };
    let rows: Vec<_> = report
        .rows
        .into_iter()
        .zip(demands)
        .map(|(r, d)| {
            let basis = match d.cost {
                Cost::Finite { .. } => "actual",
                Cost::Impulse { .. } => "inferred",
                Cost::Allocation { .. } => "allocation",
            };
            let checks: Vec<_> = r
                .checks
                .into_iter()
                .map(|c| {
                    (
                        c.unit,
                        r.duration_s,
                        c.impulse_ns,
                        c.cumulative_ns,
                        (
                            c.minimum_impulse,
                            c.continuous_firing,
                            c.qualified_impulse,
                            c.duty_cycle,
                        ),
                    )
                })
                .collect();
            let failure = match r.failure {
                Some(Failure::Exhausted {
                    shortfall_kg,
                    shortfall_m_s,
                }) => Some((shortfall_kg, shortfall_m_s)).encode(env),
                Some(Failure::Limit) => limit().encode(env),
                None => rustler::types::atom::nil().encode(env),
            };
            (
                (
                    modes[d.mode].point.isp_s(),
                    r.base_delta_v_m_s,
                    r.total_delta_v_m_s,
                    r.margin_delta_v_m_s,
                    r.required_kg,
                    r.margin_kg,
                ),
                (
                    r.mass_before_kg,
                    r.after.mass_kg(),
                    r.charged_kg,
                    r.after.consumed_kg(),
                    r.after.usable_kg(),
                ),
                (basis, r.plan_mass_offset_kg),
                checks,
                failure,
            )
        })
        .collect();
    (
        ok(),
        report.balance.consumed_kg(),
        report.balance.usable_kg(),
        report.capacities_m_s,
        report.impulses_ns,
        rows,
    )
        .encode(env)
}
