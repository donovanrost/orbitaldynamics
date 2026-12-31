use orbital_replanning_repair::{
    Activity, Number::*, PRESSURES, Pressure, RepairAction::*, Weights, terms,
};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let weights = Weights {
        churn: Float(100.0),
        movement_per_second: Float(0.01),
        risk: Integer(2),
    };
    let held = Activity {
        score: Integer(5),
        schedule_churn_s: Float(0.0),
    };
    let contact = Activity {
        score: Integer(10),
        schedule_churn_s: Float(0.0),
    };
    let clear = [0; PRESSURES];
    let original = terms(&[held, contact], &[Unaffected, Unaffected], clear, weights)?;
    assert_eq!(original.score, Float(15.0));

    // The 100..160 s grant was withdrawn. The caller supplies two equivalent
    // replacement grants with different IDs and the same new start time.
    let mut stale = clear;
    stale[Pressure::RefreshFreshness as usize] = 1;
    for (id, start_s) in [("east", 700), ("west", 700)] {
        let moved = Activity {
            schedule_churn_s: Integer(start_s - 100),
            ..contact
        };
        let repair = terms(&[held, moved], &[Unaffected, Moved], stale, weights)?;
        assert_eq!(repair.churn_count, 1);
        assert_eq!(repair.moved_seconds, Float(600.0));
        assert_eq!(repair.schedule_churn_penalty, Float(-100.0));
        assert_eq!(repair.schedule_move_penalty, Float(-6.0));
        assert_eq!(
            repair.penalties[Pressure::RefreshFreshness as usize],
            Some(Integer(-2))
        );
        assert_eq!(repair.score, Float(-93.0));
        println!("{id}: {:?}", repair.score);
    }

    // No replacement fits. The canceled delta still costs one change.
    let infeasible = terms(&[held], &[Unaffected, Canceled], clear, weights)?;
    assert_eq!(infeasible.score, Float(-95.0));
    assert_eq!(infeasible.moved_seconds, Float(0.0));
    replay()
}

// Eligibility and reservation are caller decisions. This small calendar uses
// half-open intervals and a fixed rate of one MB per second.
fn replay() -> Result<(), Box<dyn std::error::Error>> {
    use orbital_replanning_repair::replacement::{Offer, Weights, rank};
    let weights = Weights {
        churn: Float(100.0),
        movement_per_second: Float(0.01),
        risk: Integer(2),
    };
    let held = (400, 460);
    let mut occupied = vec![held];
    let mut stored_mb = 100;
    let mut used = Vec::new();
    // The 700..760 grant now ends at 730. The two offers share the grant.
    let grants = [("blocked", 410, 450), ("z", 700, 730), ("a", 700, 730)];
    for source in [100, 200] {
        let free: Vec<_> = grants
            .iter()
            .copied()
            .filter(|&(id, start, end)| {
                !used.contains(&id) && occupied.iter().all(|&(a, b)| end <= a || start >= b)
            })
            .collect();
        let offers: Vec<_> = free
            .iter()
            .map(|&(id, start, end)| Offer {
                id: id.as_bytes(),
                semantic_match: false,
                score: Integer(10),
                start_s: Integer(start),
                station_pressure: true,
                intent_pressure: false,
                contention_pressure: false,
                link_mb: Some((Integer(60), Integer(end - start))),
                resource_risks: Some(0),
            })
            .collect();
        let result = rank(Integer(source), weights, &offers)?;
        if source == 100 {
            assert_eq!(result.order, [1, 0]);
            assert_eq!(result.rows[1].shortfall_mb, Some(Integer(30)));
            assert_eq!(result.rows[1].score, Float(-100.0));
        } else {
            assert!(result.order.is_empty());
        }
        if let Some(&index) = result.order.first() {
            let (id, start, end) = free[index];
            used.push(id);
            occupied.push((start, end));
            stored_mb -= end - start;
        }
    }
    assert_eq!(used, ["a"]);
    assert_eq!(occupied, [held, (700, 730)]);
    assert_eq!(stored_mb, 70);
    Ok(())
}
