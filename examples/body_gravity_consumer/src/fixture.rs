//! Reader for this example's one-piece, one-record-per-grid fixtures only.
use orbital_astro_ephemeris::{Axes, Grid, Metadata, Output, Piece, Record, Source, Tdb, V};
type Row = (Tdb, V, V, V, V, V);
fn number(word: &str) -> f64 {
    f64::from_bits(u64::from_str_radix(word, 16).unwrap())
}

pub fn read(text: &str) -> ([(Source, f64); 2], Vec<Row>) {
    let mut lines = text.lines().map(|s| s.split_whitespace()).peekable();
    let models = std::array::from_fn(|_| {
        let mut head = lines.next().unwrap();
        assert_eq!(head.next(), Some("body"));
        let target = head.next().unwrap().parse().unwrap();
        let identity = head.next().unwrap().to_owned();
        let [gm, lo, hi] = head.map(number).collect::<Vec<_>>().try_into().unwrap();
        let mut chain = Vec::new();
        while lines
            .peek()
            .is_some_and(|line| line.clone().next() == Some("grid"))
        {
            let mut grid = lines.next().unwrap().skip(1);
            let first = grid.next().unwrap().parse().unwrap();
            let mut values = grid.map(number);
            let [init, step, mid, radius] = std::array::from_fn(|_| values.next().unwrap());
            let terms = values.collect::<Vec<_>>();
            let position = terms.chunks(3).map(|xyz| xyz.try_into().unwrap()).collect();
            chain.push(Grid {
                init,
                step,
                first,
                records: vec![Record {
                    mid,
                    radius,
                    position,
                    velocity: None,
                }],
            });
        }
        let metadata = Metadata {
            target,
            observer: 399,
            axes: Axes::Eme2000,
            output: Output::Position,
            identity,
            lo,
            hi,
        };
        let pieces = vec![Piece {
            lo,
            hi,
            include_lo: true,
            include_hi: true,
            chain,
        }];
        (Source::new(metadata, pieces).unwrap(), gm)
    });
    let rows = lines
        .map(|mut line| {
            assert_eq!(line.next(), Some("stage"));
            let [t, x, y, z, vx, vy, vz, ax, ay, az, dx, dy, dz, sx, sy, sz] =
                line.map(number).collect::<Vec<_>>().try_into().unwrap();
            (
                Tdb(t),
                [x, y, z],
                [vx, vy, vz],
                [ax, ay, az],
                [dx, dy, dz],
                [sx, sy, sz],
            )
        })
        .collect();
    (models, rows)
}

pub fn relative(observer: i64) -> Source {
    let metadata = Metadata {
        target: observer,
        observer,
        axes: Axes::Eme2000,
        output: Output::Position,
        identity: "self".into(),
        lo: 0.,
        hi: 0.,
    };
    Source::new(
        metadata,
        vec![Piece {
            lo: 0.,
            hi: 0.,
            include_lo: true,
            include_hi: true,
            chain: vec![],
        }],
    )
    .unwrap()
}
