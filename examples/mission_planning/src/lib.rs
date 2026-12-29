mod input;
pub mod orbit;
pub mod radio;
pub use input::*;
use orbit::*;
use orbital_attitude_slew::*;
use orbital_campaign_feasibility as hard;
use orbital_data_storage_ledger as ledger;
use orbital_data_storage_recorder::megabytes;
use orbital_optimization_ranking as rank;
use orbital_resources_energy as energy;
use std::f64::consts::FRAC_1_SQRT_2 as H;
use std::time::Instant;

pub const AXIS: V = V([1., 0., 0.]);
pub const BRIGHT: V = V([-0.5, 0.8660254037844386, 0.]);
pub fn mount() -> Q {
    Q::checked(Quaternion([H, 0., -H, 0.])).unwrap()
}
fn pose(v: V, epoch_s: f64) -> Endpoint {
    Endpoint {
        epoch_s,
        attitude: attitude_for(v, V([0., 0., -1.]), mount()).unwrap(),
        rate_inertial_deg_s: V::ZERO,
    }
}
fn vehicle(p: &Input) -> Vehicle {
    let wheels = Triad {
        inertia_kg_m2: [V([2., 0., 0.]), V([0., 3., 0.]), V([0., 0., 4.])],
        capacity_nms: V([0.2; 3]),
        motor_nm: V([0.1; 3]),
        momentum_headroom: 0.1,
        torque_headroom: 0.2,
        total_inertial_nms: V::ZERO,
    };
    Vehicle::new(
        Caps {
            rate: p["rate_deg_s"][0],
            accel: p["accel_deg_s2"][0],
        },
        p["settle_s"][0],
        Some(wheels),
    )
    .unwrap()
}
pub struct OptionReport {
    pub id: &'static str,
    pub target: [f64; 2],
    pub station: [f64; 2],
    pub times: [f64; 8],
    pub first: Plan,
    pub second: Plan,
    pub off_axis: f64,
    pub offer: f64,
    pub grant: orbital_link_pass::PassService,
    pub data: ledger::Report,
    pub charge: hard::ChargeOutcome,
    pub limiting_s: f64,
    pub score: i64,
    pub reasons: Vec<&'static str>,
}
impl OptionReport {
    pub fn summary(&self) -> String {
        let t = &self.data.totals;
        let s = &self.data.sources[&0];
        let status = if self.reasons.is_empty() {
            "eligible".to_string()
        } else {
            self.reasons.join("+")
        };
        let route = if self.first.obstruction.is_some() {
            "detour"
        } else {
            "direct"
        };
        let [a, b] = self.target;
        let [c, d] = self.station;
        let fields = [
            a,
            b,
            self.times[2],
            self.times[3],
            c,
            d,
            self.times[6],
            self.first.transition.required_s,
            self.second.transition.required_s,
            self.off_axis,
            self.charge.minimum_soc.margin,
            self.limiting_s,
            self.offer,
            self.grant.supported_bits,
            t.delivered.real(),
            t.backlog.real(),
            self.data.peak.real(),
            s.generated.real(),
            s.rejected.real(),
            s.overflow.real(),
            s.delivered.real(),
            s.backlog.real(),
            t.delivered.real() - s.delivered.real(),
            t.backlog.real() - s.backlog.real(),
            s.generated.real() - s.delivered.real(),
        ];
        format!(
            "{} {status} {route} {}",
            self.id,
            fields.map(|x| format!("{x:.9}")).join(" ")
        )
    }
}
pub struct Report {
    pub options: Vec<OptionReport>,
    pub refusals: Vec<(&'static str, &'static str, Error)>,
    pub winner: Option<usize>,
    pub micros: [f64; 4],
}
impl Report {
    pub fn summary(&self, name: &str) -> String {
        let winner = self.winner.map_or("none", |i| self.options[i].id);
        format!(
            "{name} {winner}\n{}",
            self.options
                .iter()
                .map(OptionReport::summary)
                .collect::<Vec<_>>()
                .join("\n")
        )
    }
}

fn storage(
    p: &Input,
    start: f64,
    end: f64,
    grant: &orbital_link_pass::PassService,
) -> ledger::Report {
    use ledger::{Activity::*, Number::Float as F, Row};
    let mut rows = vec![Row {
        start: F(start),
        end: F(end),
        amount: F(p["sensor_bps"][0]),
        activity: Generate {
            source: 0,
            kind: ledger::Kind::Product,
        },
    }];
    rows.extend(grant.intervals().map(|(a, b, r)| Row {
        start: F(a),
        end: F(b),
        amount: F(r),
        activity: Offer {
            contact: 0,
            playback_cap: F(r),
        },
    }));
    ledger::replay(&ledger::Asset {
        start: F(0.),
        stop: F(END),
        capacity: F(p["capacity_bit"][0]),
        max_write: None,
        max_read: None,
        initial: vec![(F(p["backlog_bit"][0]), Some(F(0.)))],
        contacts: 1,
        order: None,
        rows,
    })
    .unwrap()
}
fn check(p: &Input, t: [f64; 8], bits: f64, offer: f64) -> (hard::Outcome, f64) {
    let initial = p["initial_wh"][0];
    let capacity = p["battery_wh"][0];
    let deltas = [0, 1, 2, 0, 1, 3, 0]
        .into_iter()
        .zip(t.windows(2))
        .map(|(mode, w)| {
            assert!(w[0] <= w[1]);
            p["net_w"][mode] * (w[1] - w[0]) / 3600.
        })
        .collect::<Vec<_>>();
    let mut states = [energy::Outcome::default(); 7];
    energy::trace(initial, capacity, &deltas, &mut states).unwrap();
    let mut soc = initial / capacity;
    let rows = states.map(|s| {
        let before = soc;
        soc = s.charge_fraction;
        (before, soc)
    });
    let trace = hard::ChargeTrace {
        initial: initial / capacity,
        rows: &rows,
        final_soc: soc,
    };
    let link = hard::Downlink {
        capacity: hard::Capacity::SupportedBits(offer),
        required_volume_mb: megabytes(bits),
        metric: hard::Metric::CompletionFraction,
        threshold: 1.,
    };
    let outcome = hard::evaluate([hard::Candidate {
        charge: Some((trace, p["floor_soc"][0])),
        downlink: Some(link),
    }])
    .next()
    .unwrap();
    use hard::Position::*;
    let epoch = match outcome.charge.unwrap().unwrap().limiting {
        Initial => 0.,
        Before(i) => t[i],
        After(i) => t[i + 1],
        Final => END,
    };
    (outcome, epoch)
}
pub fn run(p: &Input) -> Report {
    let now = Instant::now();
    let anchors = anchors(p);
    let arc = orbit(&anchors);
    let target = site(&p["target_deg"]);
    let station = site(&p["station_deg"]);
    let [targets, stations] = windows(&arc, [target, station], 60.);
    let mut micros = [0.; 4];
    micros[0] = now.elapsed().as_secs_f64() * 1e6;
    let v = vehicle(p);
    let cones = if p["cone_deg"][0] > 0. {
        vec![Cone::new("bright", AXIS, Some(BRIGHT), p["cone_deg"][0], 180.).unwrap()]
    } else {
        vec![]
    };
    let start = pose(V(p["reference_look"][..].try_into().unwrap()), 0.);
    let mut options = Vec::new();
    let mut refusals = Vec::new();
    for (i, id) in ["east-1", "east-2", "east-3"].into_iter().enumerate() {
        let begin = Instant::now();
        let [a, b] = targets[i];
        let mid = (a + b) / 2.;
        let dwell = p["dwell_s"][i];
        let (on, off) = (mid - dwell / 2., mid + dwell / 2.);
        assert!(on >= a + 0.001 && off <= b - 0.001);
        let [rise, set] = *stations.iter().find(|s| s[0] >= off).unwrap();
        let collect = pose(los(&arc.look(target, mid).unwrap()), on);
        let down = pose(los(&arc.look(station, (rise + set) / 2.).unwrap()), rise);
        let first = match plan(&v, start, collect, Hold::BeforeSlew, &cones) {
            Ok(plan) => plan,
            Err(reason) => {
                refusals.push((id, "collection", reason));
                continue;
            }
        };
        let second = match plan(
            &v,
            Endpoint {
                epoch_s: off,
                ..collect
            },
            down,
            Hold::BeforeSlew,
            &cones,
        ) {
            Ok(plan) => plan,
            Err(reason) => {
                refusals.push((id, "downlink", reason));
                continue;
            }
        };
        assert_eq!(
            first.transition.momentum.unwrap().final_wheels_nms,
            second.transition.momentum.unwrap().initial_wheels_nms
        );
        let pointing = first.transition.pointing_at(on, AXIS).unwrap();
        let off_axis = (0..=100)
            .map(|k| {
                let ray = los(&arc.look(target, on + dwell * k as f64 / 100.).unwrap());
                pointing.dot(ray).clamp(-1., 1.).acos().to_degrees()
            })
            .fold(0., f64::max);
        micros[1] += begin.elapsed().as_secs_f64() * 1e6;
        let begin = Instant::now();
        let attitude = second.transition.at_epoch(rise).unwrap().0;
        let link = radio::Link::new(p, &arc, station, [rise, set], attitude, mount());
        let end = set.min(rise + p["grant_s"][0]);
        let offer = link.service(set).supported_bits;
        let grant = link.service(end);
        micros[2] += begin.elapsed().as_secs_f64() * 1e6;
        let begin = Instant::now();
        let data = storage(p, on, off, &grant);
        let times = [
            0.,
            on - first.transition.required_s,
            on,
            off,
            rise - second.transition.required_s,
            rise,
            end,
            END,
        ];
        let bits = dwell * p["sensor_bps"][0];
        assert_eq!(bits, (bits as i64) as f64);
        let (outcome, limiting_s) = check(p, times, bits, offer);
        let charge = outcome.charge.unwrap().unwrap();
        let mut reasons = vec![];
        if !charge.minimum_soc.passed {
            reasons.push("battery")
        }
        if !outcome.downlink.unwrap().unwrap().check.passed {
            reasons.push("capacity")
        }
        assert_eq!(outcome.eligible(), reasons.is_empty());
        if off_axis > p["half_fov_deg"][0] {
            reasons.push("fov")
        }
        let s = &data.sources[&0];
        if s.overflow.real() > 0. {
            reasons.push("overflow")
        }
        if s.delivered.real() < bits {
            reasons.push("shortfall")
        }
        options.push(OptionReport {
            id,
            target: [a, b],
            station: [rise, set],
            times,
            first,
            second,
            off_axis,
            offer,
            grant,
            data,
            charge,
            limiting_s,
            score: bits as i64,
            reasons,
        });
        micros[3] += begin.elapsed().as_secs_f64() * 1e6;
    }
    let rows: Vec<_> = options
        .iter()
        .enumerate()
        .map(|(generation, o)| rank::Candidate {
            id: o.id.as_bytes(),
            generation,
            score: rank::Score::Integer(o.score.into()),
            eligible: o.reasons.is_empty(),
        })
        .collect();
    // Only completed plans have resource evidence. Removing a refused
    // plan preserves the relative order of the remaining alternatives.
    let winner = if rows.is_empty() {
        None
    } else {
        rank::rank(&rows, rank::Direction::Maximize, 0)
            .unwrap()
            .ranking
            .selected
    };
    Report {
        options,
        refusals,
        winner,
        micros,
    }
}
