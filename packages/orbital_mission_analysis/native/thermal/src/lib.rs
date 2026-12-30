//! One held mode/phase, explicit caller endpoints, no geometry or callbacks.
use orbital_mission_analysis_thermal::{
    Coefficients, Coupling, Forcing, Heater, Limit, Network, Node, Row,
};
use rustler::{Error, NifResult};

type Bands = ((f64, f64), (f64, f64), bool);
type Switch = (usize, f64, f64, f64, bool);
type Prior = Vec<Vec<(f64, Option<f64>)>>;
type Evidence = (f64, f64, bool, Vec<(f64, Option<f64>)>);
type Output = (
    Vec<f64>,
    Vec<bool>,
    f64,
    usize,
    usize,
    (f64, f64, f64, f64),
    Vec<Evidence>,
);

#[derive(rustler::NifMap)]
struct Parameters {
    nodes: Vec<Coefficients>,
    bands: Vec<Bands>,
    edges: Vec<Coupling>,
    heaters: Vec<Switch>,
    tolerance: f64,
    budget: usize,
}

#[rustler::nif(schedule = "DirtyCpu")]
fn batch(
    p: Parameters,
    temps: Vec<f64>,
    latches: Vec<bool>,
    prior: Prior,
    times: Vec<f64>,
) -> NifResult<Vec<Output>> {
    let n = p.nodes.len();
    if !(3..=129).contains(&times.len()) || p.bands.len() != n || prior.len() != n {
        return Err(Error::BadArg);
    }
    let (nodes, forcing): (Vec<_>, Vec<_>) = p
        .nodes
        .iter()
        .zip(p.bands)
        .map(|(&(c, q, k, s, r), (survival, operating, active))| {
            (
                Node {
                    capacity_j_k: c,
                    conductance_w_k: k,
                    sink_k: s,
                    survival_k: survival.into(),
                    operating_k: operating.into(),
                },
                Forcing {
                    heat_w: q,
                    extra_conductance_w_k: 0.,
                    emission_w_k4: r,
                    operating: active,
                },
            )
        })
        .unzip();
    let (heaters, enabled): (Vec<_>, Vec<_>) = p
        .heaters
        .into_iter()
        .map(|(node, on_k, off_k, power_w, enabled)| {
            (
                Heater {
                    node,
                    on_k,
                    off_k,
                    power_w,
                },
                enabled,
            )
        })
        .unzip();
    let mut net =
        Network::new(nodes, p.edges, heaters, p.tolerance, p.budget).map_err(|_| Error::BadArg)?;
    let mut state = net
        .initial(times[0], temps, latches)
        .map_err(|_| Error::BadArg)?;
    // OTP owns historical extrema and strict ties. Seed only the accumulators
    // whose arithmetic depends on preceding chunks.
    for (h, previous) in state.history.iter_mut().zip(prior) {
        if previous.len() != 4 {
            return Err(Error::BadArg);
        }
        for (l, (outside_s, first_crossing_s)) in h.limits.iter_mut().zip(previous) {
            *l = Some(Limit {
                outside_s,
                first_crossing_s,
                margin_k: f64::MAX,
                resolved: false,
            });
        }
    }
    let mut out = Vec::with_capacity(times.len() - 1);
    for pair in times.windows(2) {
        let row = Row {
            start_s: pair[0],
            end_s: pair[1],
            forcing: Some(&forcing),
            enabled: &enabled,
        };
        // The caller handles the first uncommitted interval on its usual
        // evidence path, after running its input and budget checks.
        let Ok(r) = net.advance(&mut state, row) else {
            break;
        };
        let evidence = r
            .evidence
            .iter()
            .map(|h| {
                (
                    h.min_k,
                    h.max_k,
                    h.limits[0].is_some_and(|l| l.resolved),
                    h.limits
                        .iter()
                        .flatten()
                        .map(|l| (l.outside_s, l.first_crossing_s))
                        .collect(),
                )
            })
            .collect();
        out.push((
            r.temperatures_k,
            r.decision.latches,
            r.decision.load_w,
            r.retries,
            r.accepted,
            (r.stored_j, r.input_j, r.rejected_j, r.residual_j),
            evidence,
        ));
    }
    Ok(out)
}
rustler::init!("Elixir.Orbital.MissionAnalysis.Resource.ThermalNetwork.Native");
