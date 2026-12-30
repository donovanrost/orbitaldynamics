//! V1: prepared Declared intervals, one validated model per bounded batch.
use orbital_mission_analysis_battery_circuit as circuit;
use orbital_mission_analysis_power_balance as energy;
pub(super) type Drive = (f64, f64, f64, f64);
pub(super) type EnergyConfig = (f64, f64, f64, f64, Option<f64>, Option<f64>);
pub(super) type EnergyRow = (
    (f64, f64, f64),
    f64,
    f64,
    f64,
    Option<f64>,
    Option<f64>,
    (bool, bool, bool, bool, bool),
);

#[rustler::nif]
fn energy(
    config: EnergyConfig,
    initial: (f64, f64, f64),
    rows: Vec<Drive>,
) -> Option<Vec<EnergyRow>> {
    let (store, mut state) = store(config, initial);
    if rows.len() > 256 {
        return None;
    }
    rows.into_iter()
        .map(|(dt, g, l, p)| {
            let x = store
                .step(
                    state,
                    energy::Interval {
                        start_s: 0.,
                        end_s: dt,
                        generation_w: Some(g),
                        load_w: Some(l),
                        phase_w: Some(p),
                    },
                )
                .ok()?;
            state = x.state;
            Some(energy_row(x))
        })
        .collect()
}

pub(super) fn store(
    config: EnergyConfig,
    initial: (f64, f64, f64),
) -> (energy::Store, energy::State) {
    let (
        capacity_wh,
        reserve_wh,
        charge_efficiency,
        discharge_efficiency,
        max_charge_bus_w,
        max_discharge_bus_w,
    ) = config;
    let store = energy::Store {
        capacity_wh,
        reserve_wh,
        charge_efficiency,
        discharge_efficiency,
        max_charge_bus_w,
        max_discharge_bus_w,
    };
    let (energy_wh, unserved_wh, curtailed_wh) = initial;
    let state = energy::State {
        energy_wh,
        unserved_wh,
        curtailed_wh,
    };
    (store, state)
}

pub(super) fn energy_row(x: energy::Step) -> EnergyRow {
    let state = x.state;
    (
        (state.energy_wh, state.unserved_wh, state.curtailed_wh),
        x.battery_w,
        x.reserve_margin_wh,
        x.supply_margin_wh,
        x.discharge_margin_w,
        x.reserve_crossing_s,
        (
            x.energy_source == energy::Source::Capacity,
            x.minimum_source == energy::Source::Incoming,
            x.supply_source == energy::Source::Incoming,
            x.zero_deficit,
            x.accepted_w != x.net_w,
        ),
    )
}

pub(super) type State = (f64, f64, f64, f64, f64, f64);
pub(super) type CellTables = (
    Vec<f64>,
    Vec<f64>,
    Vec<f64>,
    Vec<f64>,
    Vec<f64>,
    Vec<f64>,
    Vec<f64>,
);
pub(super) type Ratings = ((f64, f64, f64, f64, f64), (f64, f64, f64, f64));
pub(super) type Controls = ((f64, f64), (f64, f64), f64, f64, f64, Option<f64>);
pub(super) type CircuitRow = (
    State,
    (f64, f64, f64, usize, usize),
    (f64, f64, Option<f64>, Option<f64>),
    Option<(f64, &'static str)>,
);
#[rustler::nif(schedule = "DirtyCpu")]
fn circuit(
    tables: CellTables,
    ratings: Ratings,
    controls: Controls,
    initial: State,
    rows: Vec<Drive>,
) -> Option<Vec<CircuitRow>> {
    let (pack, mut state, temp) = pack(tables, ratings, controls, initial)?;
    if rows.len() > 256 {
        return None;
    }
    rows.into_iter()
        .map(|(dt, g, l, p)| {
            let x = pack
                .step(
                    state,
                    circuit::Interval {
                        start_s: 0.,
                        end_s: dt,
                        generation_w: Some(g),
                        load_w: Some(l),
                        phase_w: Some(p),
                        temperature_k: temp,
                    },
                )
                .ok()?;
            state = x.state;
            Some(circuit_row(x))
        })
        .collect()
}

pub(super) fn pack(
    tables: CellTables,
    ratings: Ratings,
    controls: Controls,
    initial: State,
) -> Option<(circuit::Pack, circuit::State, Option<f64>)> {
    let (z, t, u, entropy, r1, charge, discharge) = tables;
    let ((reference, rc, q, ns, np), (min_v, max_v, charge_a, discharge_a)) = ratings;
    let (cw, dw, ec, ed, reserve, temp) = controls;
    let pack = circuit::Pack::new(circuit::Cell {
        z,
        t,
        u,
        entropy,
        r1,
        charge,
        discharge,
        reference,
        rc,
        q,
        ns,
        np,
        min_v,
        max_v,
        charge_a,
        discharge_a,
        cw,
        dw,
        ec,
        ed,
        reserve,
    })
    .ok()?;
    let (soc, polarization_v, throughput_ah, heat_j, unserved_wh, curtailed_wh) = initial;
    let state = circuit::State {
        soc,
        polarization_v,
        throughput_ah,
        heat_j,
        unserved_wh,
        curtailed_wh,
    };
    Some((pack, state, temp))
}

pub(super) fn circuit_row(x: circuit::Step) -> CircuitRow {
    let state = x.state;
    let crossing = x.crossing.map(|(s, m)| {
        use circuit::Mode::*;
        (
            s,
            match m {
                Temperature => "temperature",
                Empty => "empty",
                Current => "current",
                Peak => "peak",
                Cutoff => "cutoff",
                Ceiling => "ceiling",
                Cv => "cv",
                Power => "power",
            },
        )
    });
    (
        (
            state.soc,
            state.polarization_v,
            state.throughput_ah,
            state.heat_j,
            state.unserved_wh,
            state.curtailed_wh,
        ),
        (
            x.terminal_v,
            x.current_a,
            x.heat_j,
            x.substeps,
            x.cv_substeps,
        ),
        (
            x.reserve_margin,
            x.supply_margin_wh,
            x.discharge_temperature_margin_k,
            x.capability_margin_w,
        ),
        crossing,
    )
}
