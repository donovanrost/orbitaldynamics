use orbital_campaign_strategy::{number::Number::*, *};

const OBJECTIVE: Objective = Objective {
    required_contacts: Integer(2),
    planned_contacts: 1,
    required_mb: Some(Float(4.0)),
    planned_mb: Integer(3),
    contacts_declared: true,
};

fn branch() -> Branch<'static> {
    Branch {
        activities: &[],
        objectives: &[OBJECTIVE],
        priority_ratio: Some(0.5),
        fuel_mode: true,
        fuel_margin: Integer(2),
        churn_penalty: Integer(-2),
        move_penalty: Integer(-1),
        resource_adjustment: Integer(1),
        feedback_adjustment: Integer(-3),
        risk_count: 3,
        pressures: [0; PRESSURES],
        approvals: 2,
        probability: 0.5,
        weights: Weights {
            mission_value: Integer(2),
            coverage: Integer(5),
            revisit: Integer(3),
            latency: Integer(2),
            downlink_completion: Integer(8),
            fuel_preservation: Integer(4),
            schedule_stability: Integer(1),
            asset_balance: Integer(6),
            priority_commitment: Integer(10),
            risk: Integer(3),
            approval_load: Integer(1),
            probability: Integer(2),
        },
    }
}

#[test]
fn contributions_in_explanation_order() {
    use ActivityKind::*;
    let obs = Activity {
        scenario: Some(b"a"),
        score: Integer(4),
        kind: Observation {
            target: Some(b"t"),
            end_s: Integer(3),
        },
    };
    let rows = [
        obs,
        obs,
        Activity {
            kind: Downlink {
                start_s: Integer(5),
            },
            score: Integer(1),
            ..obs
        },
        Activity {
            kind: Other,
            scenario: Some(b"b"),
            score: Integer(1),
        },
    ];
    let mut b = branch();
    b.activities = &rows;
    b.pressures[0] = 2;
    let result = b.score().unwrap();
    let expected = [
        Integer(20),
        Integer(5),
        Integer(3),
        Integer(-8),
        Float(4.0),
        Integer(8),
        Integer(-3),
        Float(2.0),
        Float(5.0),
        Integer(1),
        Integer(-3),
    ];
    assert_eq!(
        result.named().take(11).map(|(_, v)| v).collect::<Vec<_>>(),
        expected
    );
    assert_eq!(result.term(Term::RiskPenalty), Integer(-3));
    assert_eq!(result.term(Term::ApprovalLoadPenalty), Integer(-2));
    assert_eq!(result.term(Term::RawScore), Float(23.0));
    assert_eq!(result.term(Term::ExpectedScore), Float(23.0));
    for (i, &key) in pressure_terms().iter().enumerate() {
        b.pressures = [0; PRESSURES];
        b.pressures[i] = 3;
        b.pressures[(i + 1) % PRESSURES] = 1;
        let r = b.score().unwrap();
        assert_eq!(r.term(key), Integer(-9));
        assert_eq!(r.term(Term::RiskPenalty), Integer(0));
    }
}

#[test]
fn missing_ids_and_equal_minima() {
    use ActivityKind::*;
    let obs = Activity {
        scenario: None,
        score: Integer(0),
        kind: Observation {
            target: None,
            end_s: Integer(2),
        },
    };
    let mut rows = [
        obs,
        obs,
        Activity {
            kind: Downlink {
                start_s: Integer(3),
            },
            ..obs
        },
        Activity {
            kind: Downlink {
                start_s: Float(3.0),
            },
            ..obs
        },
    ];
    let score = |activities: &[Activity]| {
        Branch {
            activities,
            ..branch()
        }
        .score()
        .unwrap()
    };
    let r = score(&rows);
    assert_eq!((r.targets, r.revisits), (0, 1));
    assert_eq!(r.term(Term::LatencyPenalty), Integer(-4));
    rows.swap(2, 3);
    assert_eq!(score(&rows).term(Term::LatencyPenalty), Float(-4.0));
    assert!(score(&rows[..1])
        .term(Term::LatencyPenalty)
        .as_f64()
        .is_sign_negative());
    assert_eq!(score(&[]).term(Term::LatencyPenalty), Integer(0));
}

#[test]
fn ratio_mean_and_checked_arithmetic() {
    let rows = [
        OBJECTIVE,
        Objective {
            contacts_declared: false,
            ..OBJECTIVE
        },
    ];
    let r = Branch {
        objectives: &rows,
        ..branch()
    }
    .score()
    .unwrap();
    assert_eq!(r.completion.ratio, 0.625);
    assert_eq!(r.completion.required_mb, Some(Float(8.0)));
    assert_eq!(r.completion.planned_mb, Integer(6));
    assert_eq!(Number::sum([Integer(1), Float(0.25)]), Ok(Float(1.25)));
    assert!(Number::sum([Float(-0.0)])
        .unwrap()
        .as_f64()
        .is_sign_positive());
    assert!(Integer(0)
        .negative()
        .unwrap()
        .times(Float(-1.0))
        .unwrap()
        .as_f64()
        .is_sign_negative());
    assert!(Integer(9007199254740993)
        .compare(Float(9007199254740992.0))
        .unwrap()
        .is_gt());
    assert_eq!(Integer(i64::MAX).plus(Integer(1)), Err(Error::Overflow));
    assert_eq!(Integer(i64::MIN).negative(), Err(Error::Overflow));
    let mut b = branch();
    b.probability = 1.5;
    assert_eq!(b.score().unwrap_err(), Error::InvalidProbability);
    b.probability = 0.5;
    b.pressures[0] = 4;
    assert_eq!(b.score().unwrap_err(), Error::InvalidCount);
    b.pressures[0] = 0;
    b.weights.coverage = Float(f64::NAN);
    assert_eq!(b.score().unwrap_err(), Error::NonFinite);
}
