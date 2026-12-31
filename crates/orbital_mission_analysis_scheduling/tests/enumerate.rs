use orbital_mission_analysis_scheduling::{joint, Number::Integer, Policy, Site, Window};

#[test]
fn enumerate_contested_routes() {
    let sites: Vec<_> = (1..=3)
        .map(|p| Site {
            demand_s: Integer(3),
            priority: Integer(p),
        })
        .collect();
    for seed in 0..24 {
        let rows: Vec<_> = (0..9)
            .map(|i| {
                let start = (seed * (i + 3) + 7 * i) % 11;
                Window {
                    id: format!("id-{}", 8 - i),
                    asset: format!("sat-{}", i / 3),
                    site: ((seed + i * i + i / 3) % 3) as usize,
                    start_s: Integer(start),
                    end_s: Integer(start + 2),
                    costs: Default::default(),
                    credit: None,
                }
            })
            .collect();
        let mut best = (0, Vec::new());
        for mask in 0..512 {
            let mut visits = [0; 3];
            let mut ids = Vec::new();
            let mut feasible = true;
            for (i, w) in rows.iter().enumerate() {
                if mask & (1 << i) == 0 {
                    continue;
                }
                ids.push(&w.id);
                visits[w.site] += 2;
                for (j, v) in rows.iter().enumerate().take(i) {
                    if mask & (1 << j) != 0 && w.asset == v.asset {
                        let (Integer(a), Integer(b)) = (w.start_s, v.start_s) else {
                            unreachable!()
                        };
                        feasible &= (a - b).abs() >= if w.site == v.site { 3 } else { 4 };
                    }
                }
            }
            ids.sort();
            let score = visits[0].min(3) + 2 * visits[1].min(3) + 3 * visits[2].min(3);
            if feasible && (score > best.0 || (score == best.0 && ids < best.1)) {
                best = (score, ids)
            }
        }
        let p = joint(
            &rows,
            &sites,
            Policy {
                separation_s: Integer(1),
                site_change_s: Integer(2),
                ..Policy::default()
            },
            None,
        )
        .unwrap();
        let mut ids: Vec<_> = p.bookings().iter().map(|b| &rows[b.index].id).collect();
        ids.sort();
        assert_eq!((p.score(), ids), (Integer(best.0), best.1));
    }
}

#[test]
fn word_rounding_changes_the_last_booking() {
    use orbital_mission_analysis_scheduling::{route, Conversion, Number::Float};
    let unit = 1i128 << 32;
    let sites = [
        Site {
            demand_s: Integer(unit),
            priority: Integer(2 * unit - 1),
        },
        Site {
            demand_s: Integer(unit),
            priority: Integer(1),
        },
        Site {
            demand_s: Integer(10_000),
            priority: Integer(1),
        },
    ];
    let rows: Vec<_> = [Integer(unit), Integer(unit - 2049), Float(1.0)]
        .into_iter()
        .enumerate()
        .map(|(i, credit)| Window {
            id: format!("w{i}"),
            asset: "sat".into(),
            site: i,
            start_s: Integer(i as i128),
            end_s: Integer(i as i128 + 1),
            credit: Some(credit),
            costs: Default::default(),
        })
        .collect();
    // The partial score is 2^65 - 2049. The adjacent binary64 values
    // straddle it, so adding one can make the extension lose to its prefix.
    for (conversion, count, score) in [
        (Conversion::Nearest, 2, Integer((1i128 << 65) - 2049)),
        (
            Conversion::Limbs64,
            3,
            Float(f64::from_bits(0x4400000000000000)),
        ),
    ] {
        let policy = Policy {
            conversion,
            ..Policy::default()
        };
        for p in [
            joint(&rows, &sites, policy, None).unwrap(),
            route(&rows, &sites, policy, None).unwrap(),
        ] {
            assert_eq!(p.bookings().len(), count);
            assert_eq!(p.score(), score);
        }
    }
}
