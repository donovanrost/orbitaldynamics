//! One immutable continuation per refinement phase, local to a single build.
use orbital_link_pass::{
    Clock, Contact, Controls, Error, Observation, Phase, Policy, Search, Step,
};
use rustler::{Encoder, Env, ResourceArc, Term};

rustler::atoms! {visibility,closure,done,arithmetic,invalid}

struct Pending(Search);
#[rustler::resource_impl]
impl rustler::Resource for Pending {}

type Sample = (f64, f64, Option<f64>);
type Settings = (f64, f64, f64, f64, f64, f64);
type Row = (f64, f64, f64, f64);

fn observations(samples: Vec<Sample>) -> Vec<Observation> {
    samples
        .into_iter()
        .map(|(time_s, elevation_deg, cn0_db_hz)| Observation {
            time_s,
            elevation_deg,
            cn0_db_hz,
        })
        .collect()
}

#[rustler::nif(schedule = "DirtyCpu")]
fn start(env: Env<'_>, settings: Settings, rows: Vec<Row>, samples: Vec<Sample>) -> Term<'_> {
    begin(env, settings, rows, samples)
}

#[rustler::nif]
fn start_small(env: Env<'_>, settings: Settings, rows: Vec<Row>, samples: Vec<Sample>) -> Term<'_> {
    begin(env, settings, rows, samples)
}

fn begin(env: Env<'_>, settings: Settings, rows: Vec<Row>, samples: Vec<Sample>) -> Term<'_> {
    let (
        starts_at_s,
        ends_at_s,
        max_step_s,
        time_tolerance_s,
        minimum_elevation_deg,
        acquisition_s,
    ) = settings;
    let clocks: Vec<_> = rows
        .into_iter()
        .map(
            |(closure_c_n0_db_hz, symbol_rate_sps, information_rate_bps, occupied_bandwidth_hz)| {
                Clock {
                    closure_c_n0_db_hz,
                    symbol_rate_sps,
                    information_rate_bps,
                    occupied_bandwidth_hz,
                }
            },
        )
        .collect();
    encode(
        env,
        Search::start(
            Contact {
                starts_at_s,
                ends_at_s,
            },
            Controls {
                max_step_s,
                time_tolerance_s,
            },
            Policy {
                minimum_elevation_deg,
                acquisition_s,
            },
            &clocks,
            observations(samples),
        ),
    )
}

#[rustler::nif(schedule = "DirtyCpu")]
fn supply(env: Env<'_>, pending: ResourceArc<Pending>, probes: Vec<Sample>) -> Term<'_> {
    encode(env, pending.0.supply(&observations(probes)))
}

#[rustler::nif]
fn supply_small(env: Env<'_>, pending: ResourceArc<Pending>, probes: Vec<Sample>) -> Term<'_> {
    encode(env, pending.0.supply(&observations(probes)))
}

fn encode(env: Env<'_>, step: Result<Step, Error>) -> Term<'_> {
    match step {
        Err(Error::Arithmetic) => arithmetic().encode(env),
        Err(_) => invalid().encode(env),
        Ok(Step::Probe(search)) => {
            let phase = match search.phase() {
                Phase::Visibility => visibility(),
                Phase::Closure => closure(),
            };
            let brackets: Vec<_> = search
                .brackets()
                .iter()
                .map(|b| (b.start_s, b.stop_s, b.left, b.threshold))
                .collect();
            (phase, ResourceArc::new(Pending(search)), brackets).encode(env)
        }
        Ok(Step::Done(p)) => {
            let segments: Vec<_> = p
                .segments
                .iter()
                .map(|s| (s.closure_start_s, s.starts_at_s, s.ends_at_s))
                .collect();
            let margin = p
                .margin
                .map(|e| (e.minimum_db, e.minimum_at_s, e.maximum_db, e.maximum_at_s));
            (
                done(),
                (
                    p.symbol_rate_sps,
                    p.information_rate_bps,
                    p.supported_bits,
                    p.evaluation_count,
                ),
                margin,
                p.elevation_dwell_s.to_vec(),
                segments,
            )
                .encode(env)
        }
    }
}
rustler::init!("Elixir.Orbital.Link.PassCapacity.Native");
