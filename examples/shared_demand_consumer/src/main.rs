use orbital_mission_analysis_scheduling::{
    Balances, Budget, Method, Number::Integer, Policy, Site, Window, plan,
};

fn window(id: &str, asset: &str, site: usize, start: i128, end: i128) -> Window {
    Window {
        id: id.into(),
        asset: asset.into(),
        site,
        start_s: Integer(start),
        end_s: Integer(end),
        credit: None,
        costs: Budget::from([("image".into(), 1.0)]),
    }
}

fn integer(x: orbital_mission_analysis_scheduling::Number) -> i128 {
    let Integer(n) = x else {
        panic!("expected integer fixture")
    };
    n
}

// Independent subset enumeration with chronological replay and one token
// charged per selected visit. Equal scores prefer the sorted ID list.
fn optimum(rows: &[Window], tokens: usize) -> (i128, Vec<&str>) {
    let mut best = (0, Vec::new());
    for mask in 0..1usize << rows.len() {
        let mut chosen: Vec<_> = rows
            .iter()
            .enumerate()
            .filter_map(|(i, w)| (mask & (1 << i) != 0).then_some(w))
            .collect();
        chosen.sort_by_key(|w| (integer(w.start_s), &w.id));
        let mut left = [10, 8];
        let mut score = 0;
        let mut ids = Vec::new();
        for (i, w) in chosen.iter().enumerate() {
            let same_asset = chosen[..i].iter().filter(|p| p.asset == w.asset);
            if same_asset.clone().count() >= tokens {
                break;
            }
            if let Some(p) = same_asset.last() {
                let gap = if p.site == w.site { 0 } else { 2 };
                if integer(p.end_s) + gap > integer(w.start_s) {
                    break;
                }
            }
            let credit = left[w.site].min(integer(w.end_s) - integer(w.start_s));
            if credit == 0 {
                break;
            }
            left[w.site] -= credit;
            score += credit * [2, 1][w.site];
            ids.push(w.id.as_str());
        }
        ids.sort_unstable();
        if ids.len() == chosen.len() && (score > best.0 || (score == best.0 && ids < best.1)) {
            best = (score, ids)
        }
    }
    best
}

fn main() {
    let sites = [
        Site {
            demand_s: Integer(10),
            priority: Integer(2),
        },
        Site {
            demand_s: Integer(8),
            priority: Integer(1),
        },
    ];
    let policy = Policy {
        site_change_s: Integer(2),
        ..Policy::default()
    };
    let mut rows = vec![
        window("a-red", "A", 0, 0, 6),
        window("a-early", "A", 1, 7, 13),
        window("a-late", "A", 1, 8, 12),
        window("b-red", "B", 0, 6, 12),
        window("b-blue", "B", 1, 8, 14),
        window("c-blue", "C", 1, 10, 12),
    ];
    for tokens in [0, 1, 2] {
        let balances: Balances = ["A", "B", "C"]
            .into_iter()
            .map(|a| (a.into(), Budget::from([("image".into(), tokens as f64)])))
            .collect();
        let p = plan(&rows, &sites, policy, Some(&balances)).unwrap();
        let mut ids: Vec<_> = p
            .bookings
            .iter()
            .map(|b| rows[b.index].id.as_str())
            .collect();
        ids.sort_unstable();
        let score =
            (10 - integer(p.remaining[0].demand_s)) * 2 + 8 - integer(p.remaining[1].demand_s);
        assert_eq!((score, ids.clone()), optimum(&rows, tokens));
        if tokens == 2 {
            assert_eq!(score, 26);
            assert_eq!(p.remaining[1].demand_s, Integer(2));
        }
        println!("{tokens} tokens per asset, score {score}, {ids:?}");
    }
    for i in 0..7 {
        rows.push(window(
            &format!("later-{i}"),
            "A",
            0,
            20 + i * 2,
            21 + i * 2,
        ))
    }
    let budgets: Balances = ["A", "B", "C"]
        .into_iter()
        .map(|a| (a.into(), Budget::from([("image".into(), 1.0)])))
        .collect();
    let p = plan(&rows, &sites, policy, Some(&budgets)).unwrap();
    assert_eq!(p.methods, [Method::Exact; 3]);
    assert_eq!(p.trimmed, 5);
    assert_eq!(
        p.bookings
            .iter()
            .map(|b| (rows[b.index].id.as_str(), b.credit_s))
            .collect::<Vec<_>>(),
        [
            ("a-red", Integer(6)),
            ("b-red", Integer(4)),
            ("c-blue", Integer(2))
        ]
    );
    assert_eq!(p.remaining[0].demand_s, Integer(0));
    assert_eq!(p.remaining[1].demand_s, Integer(6));
    assert!(p.balances.unwrap().values().all(|b| b["image"] == 0.0));
    println!(
        "ordered routes, {} trimmed, 6 blue seconds unmet",
        p.trimmed
    );
}
