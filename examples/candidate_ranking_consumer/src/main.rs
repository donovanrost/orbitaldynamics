use orbital_optimization_ranking::{Candidate, Direction, Score, Value::*, rank, score};

fn main() {
    let mut terms: [Vec<(&[u8], _)>; 3] = [
        vec![(b"a", Float(9007199254740992.0))],
        vec![(b"a", Integer(1 << 53)), (b"b", Integer(1))],
        vec![
            (b"c", Float(-1e16)),
            (b"a", Float(1e16)),
            (b"b", Integer(1)),
        ],
    ];
    let ids = ["local:seed", "local:x:decrease", "local:x:increase"];
    let rows: Vec<_> = terms
        .iter_mut()
        .enumerate()
        .map(|(generation, terms)| Candidate {
            id: ids[generation].as_bytes(),
            generation,
            eligible: true,
            score: score(terms).unwrap(),
        })
        .collect();
    assert_eq!(rows[1].score, Score::Integer(9007199254740993));
    assert_eq!(rows[2].score, Score::Float(0.0));
    let result = rank(&rows, Direction::Maximize, 0).unwrap();
    assert_eq!(
        result.ranking.order.iter().map(|x| x.0).collect::<Vec<_>>(),
        [1, 0, 2]
    );
    // Exact comparison selects the integer. The mixed subtraction rounds to zero.
    assert_eq!(result.improvement, Some(Score::Float(0.0)));
    assert_eq!(
        rank(&rows, Direction::Minimize, 0)
            .unwrap()
            .ranking
            .selected,
        Some(2)
    );
}
