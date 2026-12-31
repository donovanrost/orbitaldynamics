use orbital_optimization_ranking::{Candidate, Direction, Score, rank};
use orbital_optimization_search::{
    grid::Grid,
    neighborhood::{Axis, Number::Integer, Outcome, generate},
};

fn main() {
    let mut axes = [
        Axis {
            name: b"slots",
            value: Integer(2),
            step: Integer(1),
            bounds: Some((Integer(1), Integer(3))),
        },
        Axis {
            name: b"priority",
            value: Integer(1),
            step: Integer(1),
            bounds: Some((Integer(1), Integer(2))),
        },
    ];
    let poll = generate(&mut axes, 4).unwrap();
    let [Integer(priority), Integer(slots)] = [poll.seed[0].value, poll.seed[1].value] else {
        unreachable!()
    };
    let seed = [i128::from(priority), i128::from(slots)];
    let mut plans = vec![(0, seed)];
    for attempt in poll.attempts {
        if attempt.outcome == Outcome::Offered {
            let mut plan = seed;
            let Integer(to) = attempt.to else {
                unreachable!()
            };
            plan[attempt.axis] = to;
            plans.push((attempt.generation, plan));
        }
    }
    assert_eq!(plans, [(0, [1, 2]), (2, [2, 2]), (3, [1, 1]), (4, [1, 3])]);
    // Three slots exceed the grant. The caller supplies the policy and tie keys.
    let keys: [&[u8]; 4] = [b"seed", b"raise", b"short", b"long"];
    let candidates: Vec<_> = plans
        .iter()
        .zip(keys)
        .map(|(&(generation, [p, s]), id)| Candidate {
            generation,
            id,
            score: Score::Integer(10 * p + 15 * s),
            eligible: s <= 2,
        })
        .collect();
    let result = rank(&candidates, Direction::Maximize, 0).unwrap();
    assert_eq!(result.ranking.selected, Some(1));
    assert_eq!(result.improvement, Some(Score::Integer(10)));

    let epochs_s = [55, 60];
    let along_track_m_s = [5, 10];
    let burns: Vec<_> = Grid::new(epochs_s.len(), along_track_m_s.len())
        .unwrap()
        .iter()
        .map(|cell| {
            (
                cell.ordinal,
                epochs_s[cell.epoch - 1],
                along_track_m_s[cell.delta - 1],
            )
        })
        .collect();
    assert_eq!(burns, [(1, 55, 5), (2, 55, 10), (3, 60, 5), (4, 60, 10)]);
    println!("Selected generation 2. Burn grid {burns:?}");
}
