use orbital_campaign_feasibility::{self as hard, Capacity, Metric};
use orbital_campaign_strategy as strategy;
use orbital_replanning_repair::{
    self as repair,
    Number::{Float as F, Integer as I},
    RepairAction::*,
    replacement::{self, Offer},
};
use std::time::Instant;

fn offer(id: &[u8], start: i32, score: i64) -> Offer<'_> {
    Offer {
        id,
        semantic_match: false,
        score: I(score),
        start_s: I(start.into()),
        station_pressure: false,
        intent_pressure: false,
        contention_pressure: false,
        link_mb: Some((I(60), I(0))),
        resource_risks: Some(0),
    }
}

pub fn choose(
    selected: &[&str],
    station: Option<&'static str>,
    start: i32,
    stop: i32,
    soc: f64,
) -> (Option<&'static str>, [u128; 4]) {
    let now = Instant::now();
    let [held_start, held_end, failed, missed, epoch] = super::numbers("prior");
    let image = super::rows("visit")
        .find(|r| r[0] == "image" && selected.contains(&r[0]))
        .unwrap();
    let a: i32 = image[3].parse().unwrap();
    let b: i32 = image[4].parse().unwrap();
    let held = ("leo_2", held_start, held_end);
    let blocked = ("blocked", "leo_1", 70, 80);
    assert_ne!(held.0, blocked.1);
    // Mirror Replanning's spacecraft-blind accumulator, even for observations.
    let free = |left, right| left >= epoch && right <= 1000 && (left >= held.2 || right <= held.1);
    assert!(free(a, b));
    let images: Vec<_> = [("z", image[1], a, b), (image[0], image[1], a, b), blocked]
        .into_iter()
        .filter(|&(_, _, left, right)| free(left, right))
        .map(|(id, _, left, _)| offer(id.as_bytes(), left, 10))
        .collect();
    assert_eq!(images.len(), 2);
    let volume = (stop - start) / 2;
    let mut links = vec![];
    if let Some(id) = station.filter(|_| free(start, stop) && start >= b) {
        for (key, score) in [("high", 500), (id, 10)] {
            links.push(Offer {
                semantic_match: key == id,
                station_pressure: true,
                link_mb: Some((I(60), I(volume.into()))),
                ..offer(key.as_bytes(), start, score)
            });
        }
    }
    let filter = now.elapsed().as_nanos();
    let now = Instant::now();
    let weights = replacement::Weights {
        churn: I(100),
        movement_per_second: F(0.01),
        risk: I(1),
    };
    let obs = replacement::rank(I(failed.into()), weights, &images).unwrap();
    let dl = replacement::rank(I(missed.into()), weights, &links).unwrap();
    assert_eq!(obs.rows[obs.order[0]].score, F(-91.5));
    assert_eq!(images[obs.order[0]].id, b"image");
    super::oracle::order(&images, &obs);
    super::oracle::order(&links, &dl);
    let chosen = dl.order.first().map(|&i| {
        assert_eq!(dl.rows[i].shortfall_mb, Some(I((60 - volume).into())));
        assert_eq!((dl.rows[i].score, dl.rows[0].score), (F(-93.), F(397.)));
        std::str::from_utf8(links[i].id).unwrap()
    });
    assert_eq!(chosen, station);
    let rank = now.elapsed().as_nanos();
    let now = Instant::now();
    let mut activities = vec![
        repair::Activity {
            score: I(5),
            schedule_churn_s: I(0),
        },
        repair::Activity {
            score: images[obs.order[0]].score,
            schedule_churn_s: obs.rows[obs.order[0]].churn_s,
        },
    ];
    let mut counts = [0; repair::PRESSURES];
    counts[repair::Pressure::LinkCapacity as usize] = 1;
    let action = if let Some(&i) = dl.order.first() {
        activities.push(repair::Activity {
            score: links[i].score,
            schedule_churn_s: dl.rows[i].churn_s,
        });
        counts[repair::Pressure::StationCalendar as usize] = 1;
        counts[repair::Pressure::CandidateDiff as usize] = 1;
        Moved
    } else {
        Canceled
    };
    let result = repair::terms(
        &activities,
        &[Unaffected, Replaced, action],
        counts,
        repair::Weights {
            churn: I(100),
            movement_per_second: F(0.01),
            risk: I(1),
        },
    )
    .unwrap();
    let moved = if chosen.is_some() { 150. } else { 50. };
    assert_eq!(
        (result.churn_count, result.moved_seconds.as_f64()),
        (2, moved)
    );
    assert_eq!(result.schedule_churn_penalty, I(-200));
    assert_eq!(result.schedule_move_penalty.as_f64(), -moved / 100.);
    for (count, penalty) in counts.into_iter().zip(result.penalties) {
        assert_eq!(penalty, (count > 0).then_some(I(-count)));
    }
    let expected = if chosen.is_some() {
        25. - 200. - 1.5 - 3.
    } else {
        15. - 200. - 0.5 - 1.
    };
    assert!(
        (result.score.as_f64() - expected).abs() < 1e-9,
        "{result:?}"
    );
    let terms = now.elapsed().as_nanos();
    let now = Instant::now();
    strategy(b, start, volume, soc);
    (chosen, [filter, rank, terms, now.elapsed().as_nanos()])
}

fn strategy(end: i32, start: i32, volume: i32, soc: f64) {
    use strategy::{Activity, ActivityKind::*, Branch, Objective, Term::*, Weights};
    let mut activities = vec![Activity {
        scenario: Some(b"leo_1"),
        score: I(10),
        kind: Observation {
            target: Some(b"red"),
            end_s: I(end.into()),
        },
    }];
    if volume > 0 {
        activities.push(Activity {
            scenario: Some(b"leo_1"),
            score: I(10),
            kind: Downlink {
                start_s: I(start.into()),
            },
        });
    }
    let objectives = [Objective {
        required_contacts: I(1),
        planned_contacts: u64::from(volume > 0),
        required_mb: None,
        planned_mb: I(volume.into()),
        contacts_declared: true,
    }];
    let branch = Branch {
        activities: &activities,
        objectives: &objectives,
        priority_ratio: None,
        fuel_mode: false,
        fuel_margin: I(1),
        churn_penalty: I(0),
        move_penalty: I(0),
        resource_adjustment: F(7.5),
        feedback_adjustment: I(0),
        risk_count: 0,
        pressures: [0; strategy::PRESSURES],
        approvals: 0,
        probability: 1.,
        weights: Weights {
            mission_value: I(2),
            coverage: I(5),
            revisit: I(0),
            latency: F(0.25),
            downlink_completion: I(10),
            fuel_preservation: I(4),
            schedule_stability: I(1),
            asset_balance: I(1),
            priority_commitment: I(0),
            risk: I(1),
            approval_load: I(1),
            probability: I(1),
        },
    };
    let result = branch.score().unwrap();
    let expected = if volume > 0 {
        [40., 5., -15., 10., 1., 1., 49.5]
    } else {
        [20., 5., 0., 0., 1., 1., 34.5]
    };
    assert_eq!(
        [
            MissionValueScore,
            CoverageScore,
            LatencyPenalty,
            DownlinkCompletionScore,
            FuelPreservationScore,
            AssetBalanceScore,
            ExpectedScore
        ]
        .map(|k| result.term(k).as_f64()),
        expected
    );
    for floor in [0.25, 1.] {
        let check = hard::evaluate([hard::Candidate {
            charge: Some((
                hard::ChargeTrace {
                    initial: soc,
                    rows: &[],
                    final_soc: soc,
                },
                0.2,
            )),
            downlink: Some(hard::Downlink {
                capacity: Capacity::SupportedVolumeMb(volume.into()),
                required_volume_mb: 60.,
                metric: Metric::CompletionFraction,
                threshold: floor,
            }),
        }])
        .next()
        .unwrap();
        use orbital_optimization_ranking::{Candidate, Direction, Score, rank};
        let branches = ["baseline", "alpha"].map(|id| Candidate {
            id: id.as_bytes(),
            generation: 0,
            score: Score::Float(result.term(ExpectedScore).as_f64()),
            eligible: check.eligible(),
        });
        let selected = rank(&branches, Direction::Maximize, 0)
            .unwrap()
            .ranking
            .selected;
        assert_eq!(selected, (volume > 0 && floor == 0.25).then_some(1));
    }
}
