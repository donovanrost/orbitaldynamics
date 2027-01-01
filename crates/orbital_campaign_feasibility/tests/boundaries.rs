use orbital_campaign_feasibility::{
    evaluate, Candidate, Capacity::*, ChargeTrace, Downlink, Error::*, Metric::*, Position::*,
};

const LINK: Downlink = Downlink {
    capacity: SupportedBits(60_000_000.0),
    required_volume_mb: 10.0,
    metric: CompletionFraction,
    threshold: 0.75,
};
const TRACE: ChargeTrace = ChargeTrace {
    initial: 0.8,
    rows: &[(0.8, 0.25), (0.25, 0.9)],
    final_soc: 0.9,
};

#[test]
fn first_minimum_and_inclusive_comparisons() {
    for (trace, pos) in [
        (TRACE, After(0)),
        (
            ChargeTrace {
                initial: 0.25,
                ..TRACE
            },
            Initial,
        ),
        (
            ChargeTrace {
                rows: &[(0.1, 0.2)],
                ..TRACE
            },
            Before(0),
        ),
        (
            ChargeTrace {
                final_soc: 0.1,
                ..TRACE
            },
            Final,
        ),
    ] {
        let result = trace.check(0.25).unwrap();
        assert_eq!(result.limiting, pos);
    }
    let c = TRACE.check(0.25).unwrap().minimum_soc;
    assert_eq!(c.margin, 0.0);
    assert!(c.passed);
    assert!(
        TRACE
            .check(0.25_f64.next_down())
            .unwrap()
            .minimum_soc
            .passed
    );
    assert!(!TRACE.check(0.25_f64.next_up()).unwrap().minimum_soc.passed);
    for capacity in [SupportedBits(60e6), SupportedVolumeMb(7.5)] {
        for (metric, actual) in [(CompletionFraction, 0.75_f64), (ShortfallMb, 2.5)] {
            for threshold in [actual.next_down(), actual, actual.next_up()] {
                let result = Downlink {
                    metric,
                    capacity,
                    threshold,
                    ..LINK
                }
                .check()
                .unwrap();
                assert_eq!(result.check.actual, actual);
                assert_eq!(
                    result.check.passed,
                    if metric == CompletionFraction {
                        threshold <= actual
                    } else {
                        threshold >= actual
                    }
                );
                assert_eq!(result.check.margin >= 0.0, result.check.passed);
            }
        }
    }
}

#[test]
fn invalid_is_neither_missing_nor_a_measured_failure() {
    let candidate = Candidate {
        charge: Some((TRACE, 0.25)),
        downlink: Some(LINK),
    };
    let invalid = Downlink {
        required_volume_mb: f64::from_bits(1),
        ..LINK
    };
    let results: Vec<_> = evaluate([
        Candidate::default(),
        candidate,
        Candidate {
            downlink: Some(invalid),
            ..candidate
        },
        Candidate {
            charge: Some((TRACE, 1.0)),
            ..candidate
        },
    ])
    .collect();
    assert_eq!(results[0].charge, None);
    assert_eq!(results[2].downlink, Some(Err(Overflow)));
    assert_eq!(
        results[3].charge.unwrap().unwrap().minimum_soc.margin,
        -0.75
    );
    assert_eq!(
        results.iter().map(|r| r.eligible()).collect::<Vec<_>>(),
        [false, true, false, false]
    );
    for v in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
        assert_eq!(TRACE.check(v), Err(NonFiniteThreshold));
        assert_eq!(
            ChargeTrace {
                final_soc: v,
                ..TRACE
            }
            .check(0.0),
            Err(NonFiniteEvidence)
        );
        assert_eq!(
            Downlink {
                capacity: SupportedBits(v),
                ..LINK
            }
            .check(),
            Err(NonFiniteEvidence)
        );
        assert_eq!(
            Downlink {
                threshold: v,
                required_volume_mb: -1.0,
                ..LINK
            }
            .check(),
            Err(NonFiniteThreshold)
        );
    }
    assert_eq!(
        Downlink {
            capacity: SupportedBits(-f64::from_bits(1)),
            ..LINK
        }
        .check(),
        Err(EvidenceOutOfDomain)
    );
    assert_eq!(
        Downlink {
            required_volume_mb: 0.0,
            ..LINK
        }
        .check(),
        Err(ThresholdOutOfDomain)
    );
    assert_eq!(TRACE.check(1.1), Err(ThresholdOutOfDomain));
    assert_eq!(
        ChargeTrace {
            initial: -0.1,
            ..TRACE
        }
        .check(0.0),
        Err(EvidenceOutOfDomain)
    );
    for (metric, actual) in [(CompletionFraction, 1.0), (ShortfallMb, 0.0)] {
        assert_eq!(
            Downlink {
                required_volume_mb: 5.0,
                metric,
                ..LINK
            }
            .check()
            .unwrap()
            .check
            .actual,
            actual
        );
    }
}

#[test]
fn decimal_capacity_matches_direct_division_at_rounding_boundaries() {
    for required in [1.0, 7.5, 10.0, 120.0] {
        let exact: f64 = required * 8e6;
        for bits in [
            -0.0,
            0.0,
            f64::from_bits(1),
            f64::MIN_POSITIVE.next_down(),
            exact.next_down(),
            exact,
            exact.next_up(),
            f64::MAX,
        ] {
            let mb = bits / 8e6;
            for (metric, threshold) in [
                (CompletionFraction, 1.0_f64.next_down()),
                (CompletionFraction, 1.0),
                (ShortfallMb, 0.0),
                (ShortfallMb, required.next_up() - required),
            ] {
                let link = Downlink {
                    required_volume_mb: required,
                    capacity: SupportedBits(bits),
                    metric,
                    threshold,
                };
                let actual = link.check().unwrap();
                let expected = Downlink {
                    capacity: SupportedVolumeMb(mb),
                    ..link
                }
                .check()
                .unwrap();
                assert_eq!(actual.supported_volume_mb.to_bits(), mb.to_bits());
                assert_eq!(
                    actual.check.actual.to_bits(),
                    expected.check.actual.to_bits()
                );
                assert_eq!(
                    actual.check.margin.to_bits(),
                    expected.check.margin.to_bits()
                );
                assert_eq!(actual.check.passed, expected.check.passed);
            }
        }
    }
}
