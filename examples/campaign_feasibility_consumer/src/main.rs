use orbital_campaign_feasibility::{
    Candidate, Capacity, ChargeTrace, Downlink, Metric, Position, evaluate,
};
use orbital_optimization_ranking::{self as ranking, Direction, Score};
use orbital_resources_energy::{Outcome, trace};

fn main() {
    // Each option starts with 80 Wh, collects, then recharges before contact.
    let options = [("early", 60.0, 10), ("middle", 20.0, 9), ("late", 10.0, 9)];
    let histories = options.map(|(_, cost, _)| {
        let mut states = [Outcome::default(); 2];
        trace(80.0, 100.0, &[-cost, 50.0], &mut states).unwrap();
        let [a, b] = states.map(|s| s.charge_fraction);
        [(0.8, a), (a, b)]
    });
    for minimum in [0.5, 0.75] {
        let results: Vec<_> = evaluate(histories.iter().map(|rows| Candidate {
            charge: Some((
                ChargeTrace {
                    initial: 0.8,
                    rows,
                    final_soc: rows[1].1,
                },
                minimum,
            )),
            downlink: Some(Downlink {
                capacity: Capacity::SupportedBits(500_000.0 * 120.0),
                required_volume_mb: 10.0,
                metric: Metric::CompletionFraction,
                threshold: 0.75,
            }),
        }))
        .collect();
        let battery = results[0].charge.unwrap().unwrap();
        assert_eq!(battery.limiting, Position::After(0));
        assert_eq!(battery.minimum_soc.margin, 20.0 / 100.0 - minimum);
        let rows: Vec<_> = options
            .iter()
            .enumerate()
            .map(|(generation, (id, _, score))| ranking::Candidate {
                id: id.as_bytes(),
                generation,
                score: Score::Integer(*score),
                eligible: results[generation].eligible(),
            })
            .collect();
        let winner = ranking::rank(&rows, Direction::Maximize, 0)
            .unwrap()
            .ranking
            .selected
            .map(|i| options[i].0);
        println!(
            "minimum SOC {minimum}, selected {winner:?}, early margin {}",
            battery.minimum_soc.margin
        );
        assert_eq!(winner, if minimum == 0.5 { Some("middle") } else { None });
    }
}
