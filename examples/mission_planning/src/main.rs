use mission_planning::*;
use std::time::Instant;
fn main() {
    let args: Vec<_> = std::env::args().skip(1).collect();
    if args == ["--summary"] {
        for (name, delta) in CASES {
            println!("{}", run(&input(delta)).summary(name));
        }
        return;
    }
    if !matches!(args.as_slice(), [] | [_])
        && !matches!(args.as_slice(), [_, flag] if flag=="--measure")
        || args
            .first()
            .is_some_and(|name| !CASES.iter().any(|(n, _)| n == name))
    {
        eprintln!(
            "usage: mission_planning --summary | [nominal|battery|recorder|keepout|contact [--measure]]"
        );
        std::process::exit(2);
    }
    for (name, delta) in CASES {
        let p = input(delta);
        if args.first().is_some_and(|s| s != name) {
            continue;
        }
        if args.get(1).is_some_and(|s| s == "--measure") {
            let mut samples = [vec![], vec![], vec![], vec![], vec![]];
            for _ in 0..101 {
                let start = Instant::now();
                let report = std::hint::black_box(run(&p));
                samples[4].push(start.elapsed().as_secs_f64() * 1e6);
                for (column, x) in samples.iter_mut().zip(report.micros) {
                    column.push(x)
                }
            }
            let medians = samples.map(|mut v| {
                v.sort_by(f64::total_cmp);
                v[50]
            });
            println!(
                "{name} median us [orbit/windows, pointing, RF, resources/checks, total] {medians:?}"
            );
            continue;
        }
        let r = run(&p);
        println!(
            "{name} selected {}",
            r.winner.map_or("none", |i| r.options[i].id)
        );
        for (id, leg, error) in &r.refusals {
            println!("  {id} refused {leg} leg: {}", error.label());
        }
        for o in &r.options {
            let t = &o.data.totals;
            let s = &o.data.sources[&0];
            let status = if o.reasons.is_empty() {
                "eligible".into()
            } else {
                o.reasons.join(", ")
            };
            println!(
                "  {} ({status}) collect {:.3}..{:.3} s, grant {:.3}..{:.3} s, SOC margin {:+.6} at {:.3} s",
                o.id,
                o.times[2],
                o.times[3],
                o.times[5],
                o.times[6],
                o.charge.minimum_soc.margin,
                o.limiting_s
            );
            println!("    minimum observed RF margin {:+.3} dB", o.margin_db);
            for (leg, plan) in [("collection", &o.first), ("downlink", &o.second)] {
                if let Some(block) = plan.obstruction {
                    println!(
                        "    {leg} direct path blocked {block:?}, safe detour {:.3} s after {} trials",
                        plan.transition.required_s,
                        plan.search.as_ref().unwrap().tried
                    )
                }
            }
            println!(
                "    bits potential {:.3}, allocated {:.3}, delivered {:.3}, peak {:.3}, remaining {:.3}",
                o.offer,
                o.grant.supported_bits,
                t.delivered.real(),
                o.data.peak.real(),
                t.backlog.real()
            );
            println!(
                "    product generated {}, rejected {}, overflow {}, delivered {:.3}, remaining {:.3}, shortfall {:.3}",
                s.generated.real(),
                s.rejected.real(),
                s.overflow.real(),
                s.delivered.real(),
                s.backlog.real(),
                s.generated.real() - s.delivered.real()
            );
            println!(
                "    initial inventory delivered {:.3}, remaining {:.3}",
                t.delivered.real() - s.delivered.real(),
                t.backlog.real() - s.backlog.real()
            );
        }
    }
}
