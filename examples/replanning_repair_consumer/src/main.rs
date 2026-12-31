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
    Ok(())
}
