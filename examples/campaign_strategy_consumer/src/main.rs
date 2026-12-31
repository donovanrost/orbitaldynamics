use orbital_campaign_feasibility::{Candidate, Capacity, ChargeTrace, Downlink, Metric, evaluate};
use orbital_campaign_strategy::{
    Activity, ActivityKind, Branch, Number::*, Objective, PRESSURES, Term, Weights,
};
use orbital_optimization_ranking::{self as ranking, Direction, Score};

fn main() {
    let ids = ["urgent", "zulu", "alpha"];
    let objectives = [Objective {
        required_contacts: Integer(1),
        planned_contacts: 0,
        required_mb: None,
        planned_mb: Integer(0),
        contacts_declared: true,
    }];
    let activities = [20, 10, 10].map(|n| {
        [Activity {
            scenario: Some(b"leo"),
            score: Integer(n),
            kind: ActivityKind::Observation {
                target: Some(b"site"),
                end_s: Integer(60),
            },
        }]
    });
    let branches = activities.each_ref().map(|rows| Branch {
        activities: rows,
        objectives: &objectives,
        priority_ratio: None,
        fuel_mode: false,
        fuel_margin: Float(1.0),
        churn_penalty: Integer(0),
        move_penalty: Integer(0),
        resource_adjustment: Integer(0),
        feedback_adjustment: Integer(0),
        risk_count: 1,
        pressures: [0; PRESSURES],
        approvals: 0,
        probability: 0.5,
        weights: Weights {
            mission_value: Integer(2),
            coverage: Integer(5),
            revisit: Integer(0),
            latency: Float(0.01),
            downlink_completion: Integer(10),
            fuel_preservation: Integer(4),
            schedule_stability: Integer(1),
            asset_balance: Integer(1),
            priority_commitment: Integer(0),
            risk: Integer(3),
            approval_load: Integer(1),
            probability: Integer(1),
        },
    });
    let scores: Vec<_> = orbital_campaign_strategy::evaluate(&branches)
        .map(|r| r.unwrap().term(Term::ExpectedScore))
        .collect();
    // (2 * value + 5 coverage + 1 fuel + 1 balance - 3 risk) / 2.
    assert_eq!(scores, [Float(22.0), Float(12.0), Float(12.0)]);
    for (threshold, expected) in [(0.75, Some("alpha")), (1.0, None)] {
        let checks = evaluate([4.0, 8.0, 8.0].map(|mb| Candidate {
            charge: Some((
                ChargeTrace {
                    initial: 0.8,
                    rows: &[(0.8, 0.6)],
                    final_soc: 0.6,
                },
                0.5,
            )),
            downlink: Some(Downlink {
                capacity: Capacity::SupportedVolumeMb(mb),
                required_volume_mb: 10.0,
                metric: Metric::CompletionFraction,
                threshold,
            }),
        }));
        let rows: Vec<_> = checks
            .enumerate()
            .map(|(i, c)| ranking::Candidate {
                id: ids[i].as_bytes(),
                // Neutralize generation so the strategy tie breaker is ID.
                generation: 0,
                score: Score::Float(scores[i].as_f64()),
                eligible: c.eligible(),
            })
            .collect();
        let winner = ranking::rank(&rows, Direction::Maximize, 0)
            .unwrap()
            .ranking
            .selected
            .map(|i| ids[i]);
        assert_eq!(winner, expected);
        println!("Minimum completion {threshold}, selected {winner:?}");
    }
}
