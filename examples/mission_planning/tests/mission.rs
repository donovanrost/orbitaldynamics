use mission_planning::{orbit::*, *};
use orbital_data_storage_recorder::{Flow, Interval, balance};
use orbital_link_pass::Reception;

#[test]
fn outcomes() {
    let base = input("");
    let mut expected = include_str!("../expected/results.txt").lines();
    for ((name, delta), key) in
        CASES
            .into_iter()
            .zip(["", "floor_soc", "backlog_bit", "cone_deg", "grant_s"])
    {
        let p = input(delta);
        assert_eq!(
            p.iter()
                .filter(|(k, v)| base[*k] != **v)
                .map(|(k, _)| *k)
                .collect::<Vec<_>>(),
            key.split_whitespace().collect::<Vec<_>>()
        );
        let r = run(&p);
        assert!(r.refusals.is_empty());
        let text = r.summary(name);
        assert_eq!(text, run(&p).summary(name));
        for line in text.lines() {
            let mut fields = expected.next().unwrap().split_whitespace();
            for word in line.split_whitespace() {
                let want = fields.next().unwrap();
                if let Ok(n) = want.parse::<f64>() {
                    assert!(
                        (word.parse::<f64>().unwrap() - n).abs() <= 1e-8 + 1e-12 * n.abs(),
                        "{word} vs {want}"
                    );
                } else {
                    assert_eq!(word, want)
                }
            }
            assert!(fields.next().is_none());
        }
        assert_eq!(
            r.winner,
            r.options.iter().position(|o| o.reasons.is_empty())
        );
        for (i, o) in r.options.iter().enumerate() {
            let [_, slew, on, off, next, rise, end, _] = o.times;
            assert!(o.times.windows(2).all(|w| w[0] <= w[1]));
            assert!(
                on > o.target[0] + 0.001
                    && off < o.target[1] - 0.001
                    && rise == o.station[0]
                    && end <= o.station[1]
            );
            let mut t = rise;
            let capacity = p["capacity_bit"][0];
            let step = |stored, generated, offer, duration_s| {
                balance(
                    stored,
                    capacity,
                    Interval {
                        duration_s,
                        flow: Flow {
                            generated,
                            write_limit: generated,
                            offer,
                            tx_cap: offer,
                            read_limit: offer,
                        },
                    },
                )
                .unwrap()
            };
            let initial = p["backlog_bit"][0];
            let collect = step(initial, p["sensor_bps"][0], 0., off - on);
            let mut fill = collect.fill;
            let mut assigned = 0.;
            for (a, b, rate) in o.grant.intervals() {
                assert!(t <= a && a < b && b <= end);
                t = b;
                assigned += (b - a) * rate;
                fill = step(fill, 0., rate, b - a).fill;
            }
            let s = &o.data.sources[&0];
            let totals = &o.data.totals;
            let old = initial.min(assigned);
            assert_eq!(o.data.contacts[&0].by_source[&None].real(), old);
            assert_eq!(assigned, o.grant.supported_bits);
            assert_eq!(collect.overflow, s.overflow.real());
            assert_eq!(collect.fill, o.data.peak.real());
            assert_eq!(fill, totals.backlog.real());
            assert_eq!(old + s.delivered.real(), totals.delivered.real());
            assert_eq!(initial - old + s.backlog.real(), fill);
            assert_eq!(
                s.generated.real(),
                s.rejected.real() + s.overflow.real() + s.delivered.real() + s.backlog.real()
            );
            if name == "contact" {
                assert!(assigned < o.offer && s.delivered.real() > 0. && s.backlog.real() > 0.)
            }
            if name == "recorder" {
                assert!(s.overflow.real() > 0. && fill > 0.)
            }
            let w = &p["net_w"];
            let wh = p["initial_wh"][0]
                + (w[1] * (on - slew + rise - next) + w[2] * p["dwell_s"][i] + w[3] * (end - rise))
                    / 3600.;
            assert!(
                (wh / p["battery_wh"][0] - p["floor_soc"][0] - o.charge.minimum_soc.margin).abs()
                    < 1e-12
            );
            assert_eq!(o.limiting_s, end);
            if Some(i) == r.winner {
                assert!(
                    s.delivered.real() == o.score as f64
                        && s.overflow.real() == 0.
                        && o.off_axis <= p["half_fov_deg"][0]
                        && o.charge.minimum_soc.passed
                        && o.offer >= o.score as f64
                );
            }
        }
    }
    assert!(expected.next().is_none());
}
#[test]
fn crossings_and_service() {
    let p = input("");
    let rows = anchors(&p);
    let arc = orbit(&rows);
    let sites = [site(&p["target_deg"]), site(&p["station_deg"])];
    for ((s, mask), (coarse, fine)) in sites.into_iter().zip([10., 5.]).zip(
        windows(&arc, sites, 60.)
            .into_iter()
            .zip(windows(&arc, sites, 30.)),
    ) {
        assert_eq!(coarse.len(), fine.len());
        for (a, b) in coarse.iter().zip(fine) {
            for (i, &t) in a.iter().enumerate() {
                assert!((t - b[i]).abs() <= 0.001);
                for dt in [-0.002, 0.002] {
                    assert_eq!(
                        arc.look(s, t + dt).unwrap().elevation_deg > mask,
                        (dt > 0.) == (i == 0)
                    );
                }
            }
        }
    }
    for o in run(&p).options {
        let [rise, set] = o.station;
        let q = o.second.transition.at_epoch(rise).unwrap().0;
        let l = radio::Link::new(&p, &arc, sites[1], o.station, q, mount());
        for (end, bits) in [
            (set, o.offer),
            (o.times[6], o.grant.supported_bits),
            (rise + 32., l.service(rise + 32.).supported_bits),
        ] {
            let n = ((end - rise) / 0.05).ceil() as usize;
            let dt = (end - rise) / n as f64;
            let closed=(0..n).filter(|&i|{
 let g=l.geometry(rise+(i as f64+0.5)*dt);
 matches!(l.radio.sample(g,l.policy.minimum_elevation_deg).unwrap(),Reception::Cn0DbHz(v) if v>=l.clock.closure_c_n0_db_hz)
 }).count();
            // This high-margin link has one continuous closure above the mask.
            assert_eq!(closed, n);
            let estimate =
                (closed as f64 * dt - l.policy.acquisition_s) * l.clock.information_rate_bps;
            assert!((bits - estimate).abs() <= 0.002 * l.clock.information_rate_bps);
        }
    }
}
#[test]
fn detours() {
    let p = input(CASES[3].1);
    let limit = p["cone_deg"][0].to_radians().cos();
    let direct = run(&input(""));
    for (o, d) in run(&p).options.iter().zip(direct.options) {
        let t = &d.first.transition;
        let dot = |s| t.pointing_at(s, AXIS).unwrap().dot(BRIGHT);
        assert!(dot(0.) < limit && dot(d.times[2]) < limit);
        assert!((1..1000).any(|k| dot(d.times[1] + t.required_s * k as f64 / 1000.) > limit));
        assert!(o.first.obstruction.unwrap().margin_deg < 0.);
        assert_eq!(o.first.search.as_ref().unwrap().tried, 40);
        for t in [&o.first.transition, &o.second.transition] {
            assert!(t.required_s <= t.available_s);
            for phase in &t.phases {
                for k in 0..=100 {
                    let s = t.origin_s
                        + phase.start_s
                        + (phase.end_s - phase.start_s) * k as f64 / 100.;
                    assert!(t.pointing_at(s, AXIS).unwrap().dot(BRIGHT) <= limit + 1e-12);
                }
            }
        }
    }
}

#[test]
fn impossible_deadlines_do_not_reach_ranking() {
    let r = run(&input("settle_s 20000"));
    assert!(r.winner.is_none() && r.options.is_empty());
    assert_eq!(r.refusals.len(), 3);
    for (_, leg, reason) in r.refusals {
        assert_eq!(leg, "collection");
        assert!(matches!(
            reason,
            orbital_attitude_slew::Error::InsufficientTime { .. }
        ));
    }
}
