//! Ten held 10 s intervals, elapsed TAI seconds from J2000.
mod model;
#[cfg(test)]
mod tests;

use model::{Case, cases};
use orbital_mission_analysis_battery_circuit as cell;
use orbital_mission_analysis_electrothermal as coupled;
use orbital_mission_analysis_power_loop::{Interval, Progress, Replay};
use orbital_mission_analysis_solar as solar;
use orbital_mission_analysis_thermal as thermal;
use orbital_mission_analysis_timeline as recorder;

const N: usize = 10;
const STEP: f64 = 10.;
const IDS: [&str; 2] = ["wing", "bus"];

#[derive(Clone, Copy, Debug, PartialEq)]
struct Event {
    epoch: f64,
    component: &'static str,
    check: &'static str,
    margin: f64,
    unit: &'static str,
}

impl Event {
    fn priority(&self) -> usize {
        match self.component {
            "battery" => 0,
            "recorder" => 2,
            _ => 1,
        }
    }
}

#[derive(Debug, PartialEq)]
struct History {
    power: Progress<cell::State, cell::Violations>,
    thermal: thermal::State,
    recorder: recorder::State,
    rows: Vec<(coupled::Report<solar::Reading, cell::Step>, recorder::Row)>,
    first: Option<Event>,
}

impl History {
    fn new(case: Case) -> Self {
        Self {
            power: Replay::new(
                &model::pack(case.reserve),
                cell::State {
                    soc: 0.6,
                    ..Default::default()
                },
            )
            .progress(),
            thermal: model::network(case.hot)
                .initial(0., vec![298., 280.], vec![false])
                .unwrap(),
            recorder: recorder::State {
                stored: 8.,
                ..Default::default()
            },
            rows: Vec::with_capacity(N),
            first: None,
        }
    }

    fn observe(&mut self, event: Event) {
        if self.first.is_none_or(|old| {
            (event.epoch, event.priority(), event.component)
                < (old.epoch, old.priority(), old.component)
        }) {
            self.first = Some(event);
        }
    }

    fn limits(
        &mut self,
        start: f64,
        report: &coupled::Report<solar::Reading, cell::Step>,
        issue: Option<recorder::Violation>,
        row: &recorder::Row,
    ) {
        let index = self.rows.len();
        let e = self.power.evidence;
        let step = report.storage;
        for (at, check, margin, unit) in [
            (e.reserve, "reserve", Some(step.reserve_margin), "SOC"),
            (e.supply, "supply", Some(step.supply_margin_wh), "Wh"),
            (
                e.capability.map(|(i, t, _)| (i, t)),
                "capability",
                step.capability_margin_w,
                "W",
            ),
            (
                e.temperature,
                "temperature",
                step.discharge_temperature_margin_k,
                "K",
            ),
        ] {
            if let Some((i, t)) = at
                && i == index
            {
                self.observe(Event {
                    epoch: start + t,
                    component: "battery",
                    check,
                    margin: margin.unwrap(),
                    unit,
                });
            }
        }
        for (component, h) in IDS.into_iter().zip(&report.thermal.evidence) {
            for limit in h.limits.iter().flatten() {
                if let Some(epoch) = limit.first_crossing_s
                    && epoch >= start
                    && limit.margin_k < 0.
                {
                    self.observe(Event {
                        epoch,
                        component,
                        check: "thermal",
                        margin: limit.margin_k,
                        unit: "K",
                    });
                }
            }
        }
        if let Some(v) = issue {
            use recorder::Limit::*;
            let (check, margin, unit) = match v.limit {
                Read => ("read", row.reservation.unwrap().read_margin, "bit/s"),
                Delivery => ("delivery", row.reservation.unwrap().delivery_margin, "bit"),
                Reserve => ("headroom", row.reserve_margin.unwrap(), "bit"),
                Capacity => ("capacity", row.capacity_margin, "bit"),
                Write => ("write", row.write_margin, "bit/s"),
            };
            self.observe(Event {
                epoch: v.crossing,
                component: "recorder",
                check,
                margin,
                unit,
            });
        }
    }
}

#[derive(Debug, PartialEq)]
enum Stop {
    Pair(coupled::Stop<solar::Error, cell::Error>),
    UnknownTraffic(usize),
    InvalidTraffic(recorder::Error),
}

#[derive(Clone, Copy)]
struct Input {
    position_km: [f64; 3],
    wxyz: [f64; 4],
    heat_w: Option<f64>,
    traffic: Option<f64>,
}

fn inputs(case: Case) -> [Input; N] {
    std::array::from_fn(|i| Input {
        position_km: if i as f64 * STEP < case.eclipse {
            [2., 0., 0.]
        } else {
            [-2., 0., 0.]
        },
        wxyz: [1., 0., 0., 0.],
        heat_w: Some(1.),
        traffic: Some(3.),
    })
}

// The contact covers the full grid. Stage the independent recorder sweep
// once per segment and publish only the prefix accepted by both models.
fn run(case: Case, history: &mut History, data: &[Input]) -> Result<(), Stop> {
    let base = history.power.completed;
    let spans: Vec<_> = data
        .iter()
        .enumerate()
        .map(|(j, input)| {
            let start = (base + j) as f64 * STEP;
            recorder::Span {
                start,
                end: start + STEP,
                generation: input.traffic,
                phase_rate: 0.,
                tx_cap: Some(2.),
                required: Some(case.required),
            }
        })
        .collect();
    let staged = recorder::replay(
        recorder::Limits {
            capacity: 100000.,
            reserve: 0.,
            write: 6.,
            read: 4.,
        },
        history.recorder,
        &spans,
        &[recorder::Contact {
            start: 0.,
            end: N as f64 * STEP,
            offer: 8.,
        }],
    )
    .map_err(Stop::InvalidTraffic)?;
    let pack = model::pack(case.reserve);
    let mut power = Replay::resume(&pack, history.power);
    let mut network = model::network(case.hot);
    let mut array = model::array([1., 0., 0.]);
    for (mut row, input) in staged.rows.into_iter().zip(data) {
        let temperatures = [Some(history.thermal.temperatures_k[0])];
        let electrical = Interval {
            start_s: row.start,
            end_s: row.end,
            input: solar::Sample {
                epoch_s: row.start + STEP / 2.,
                position_km: input.position_km,
                sun_direction: [1., 0., 0.],
                sun_position_km: None,
                wxyz: input.wxyz,
                temperatures_k: &temperatures,
            },
            load_w: Some(1.),
            phase_w: Some(0.25),
            temperature_k: None,
        };
        let heat = input.heat_w.map(|heat_w| {
            [
                thermal::Forcing {
                    heat_w,
                    operating: true,
                    ..Default::default()
                },
                thermal::Forcing::default(),
            ]
        });
        let thermal = thermal::Row {
            start_s: row.start,
            end_s: row.end,
            enabled: &[true],
            forcing: heat.as_ref().map(|h| h.as_slice()),
        };
        let report = coupled::advance(
            &mut power,
            &mut array,
            &mut network,
            &mut history.thermal,
            electrical,
            thermal,
            Some(0),
        )
        .map_err(Stop::Pair)?;
        history.power = power.progress();
        history.recorder = row.state;
        let issue = staged.first_violation.filter(|v| v.row == row.span);
        history.limits(row.start, &report, issue, &row);
        row.span += base;
        history.rows.push((report, row));
    }
    if let Some((i, _)) = staged.unknown {
        return Err(Stop::UnknownTraffic(base + i));
    }
    Ok(())
}

fn main() {
    for case in cases() {
        let mut h = History::new(case);
        run(case, &mut h, &inputs(case)).unwrap();
        assert_eq!(h.first.map_or("none", |e| e.check), case.expected);
        println!(
            "{}  t={} s  SOC={:.9}  wing={:.6} K  stored={} bit  first={:?}",
            case.name,
            h.thermal.time_s,
            h.power.state.soc,
            h.thermal.temperatures_k[0],
            h.recorder.stored,
            h.first
        );
    }
}
