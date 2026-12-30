//! Spacecraft-major native f64 rows: epoch (s), inertial position (km), velocity (km/s).
use orbital_j2::{Coast, Controls, State, Zonal};
use rustler::{Atom, Binary, Env, OwnedBinary};

rustler::atoms! { invalid_input, batch_limit, numerical_failure, allocation_failed }
const ROW: usize = 56;

#[rustler::nif]
fn loaded() -> bool {
    true
}

#[rustler::nif(schedule = "DirtyCpu")]
fn integrate<'a>(
    env: Env<'a>,
    seeds: Binary<'a>,
    gravity: (f64, f64),
    duration: f64,
    cadence: f64,
    max_step: f64,
) -> Result<Binary<'a>, Atom> {
    let (mu, zonal) = gravity;
    if seeds.is_empty()
        || !seeds.len().is_multiple_of(ROW)
        || ![mu, zonal, duration, cadence, max_step]
            .into_iter()
            .all(f64::is_finite)
        || mu <= 0.
        || zonal < 0.
        || !(0.0..=86400.0).contains(&duration)
        || cadence < 1.
        || cadence.fract() != 0.
        || max_step < 1.
        || max_step.fract() != 0.
        || max_step > cadence
    {
        return Err(invalid_input());
    }
    let coast = Coast::from_prepared(mu, Zonal { km5_s2: zonal }).map_err(|_| invalid_input())?;
    let n = seeds.len() / ROW;
    let full = (duration / cadence).floor() as usize;
    // Match Scenario.last_sample_index, including a shortened final interval.
    let last = full + usize::from(duration - full as f64 * cadence > 1e-12);
    if n > 16
        || n * (last + 1) * ROW > 8 * 1024 * 1024
        || n * (duration.ceil() as usize) > 16 * 86400
    {
        return Err(batch_limit());
    }
    let mut output = OwnedBinary::new(n * (last + 1) * ROW).ok_or_else(allocation_failed)?;
    let mut rows = output.as_mut_slice().as_chunks_mut::<ROW>().0.iter_mut();
    for seed in seeds.as_chunks::<ROW>().0 {
        let [t, x, y, z, u, v, w]: [f64; 7] =
            std::array::from_fn(|i| f64::from_ne_bytes(seed[i * 8..i * 8 + 8].try_into().unwrap()));
        if ![t, x, y, z, u, v, w].into_iter().all(f64::is_finite) || x * x + y * y + z * z == 0. {
            return Err(invalid_input());
        }
        let mut s = State {
            time_s: t,
            position_km: [x, y, z],
            velocity_km_s: [u, v, w],
        };
        rows.next().unwrap().copy_from_slice(seed);
        let mut elapsed = 0.;
        for i in 1..=last {
            let end = if i == last {
                duration
            } else {
                i as f64 * cadence
            };
            // The batch covers at most one day and steps are at least one second.
            s.advance(
                &coast,
                Controls {
                    remaining_s: end - elapsed,
                    max_step_s: max_step,
                    max_steps: 86400,
                },
            )
            .map_err(|_| numerical_failure())?;
            elapsed = end;
            for (dst, value) in rows.next().unwrap().as_chunks_mut::<8>().0.iter_mut().zip(
                std::iter::once(s.time_s)
                    .chain(s.position_km)
                    .chain(s.velocity_km_s),
            ) {
                dst.copy_from_slice(&value.to_ne_bytes());
            }
        }
    }
    Ok(output.release(env))
}
rustler::init!("Elixir.Orbital.Astro.Propagators.J2.Batch");
