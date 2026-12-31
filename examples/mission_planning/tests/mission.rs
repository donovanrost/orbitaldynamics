use mission_planning::{orbit::*, *};
use orbital_attitude_slew::{Axial, V};
use orbital_data_storage_recorder::{Flow, Interval, balance};
use orbital_link_pass::{Reception, Triad};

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
                on > o.target[0] + p["guard_s"][0]
                    && off < o.target[1] - p["guard_s"][0]
                    && rise == o.station[0]
                    && end <= o.station[1]
            );
            for (plan, start, stop) in [(&o.first, 0., on), (&o.second, off, rise)] {
                let motion = &plan.transition;
                for epoch in [start, stop] {
                    assert_eq!(
                        motion.at_epoch(epoch).unwrap().rate_inertial_deg_s.vector(),
                        V::ZERO
                    );
                }
                let h = motion.momentum.as_ref().unwrap();
                assert_eq!(h.total_inertial_nms, V::ZERO);
                assert_eq!(h.initial_wheels_nms, Axial::Triad([0.; 3]));
                assert_eq!(h.final_wheels_nms, Axial::Triad([0.; 3]));
            }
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
            let mut wh = p["initial_wh"][0];
            let mut minimum = wh;
            let mut epoch = 0.;
            for (power, dt, stop) in [
                (w[0], slew, slew),
                (w[1], on - slew, on),
                (w[2], p["dwell_s"][i], off),
                (w[0], next - off, next),
                (w[1], rise - next, rise),
                (w[3], end - rise, end),
                (w[0], p["horizon_s"][0] - end, p["horizon_s"][0]),
            ] {
                wh = (wh + power * dt / 3600.).clamp(0., p["battery_wh"][0]);
                if wh < minimum {
                    minimum = wh;
                    epoch = stop;
                }
            }
            assert!(
                (minimum / p["battery_wh"][0] - p["floor_soc"][0] - o.charge.minimum_soc.margin)
                    .abs()
                    < 1e-12
            );
            assert_eq!(o.limiting_s, epoch);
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
    let source = source(&rows);
    let arc = orbit(&p, &source);
    let sites = [site(&p, &p["target_deg"]), site(&p, &p["station_deg"])];
    for ((s, mask), (coarse, fine)) in sites
        .into_iter()
        .zip([p["target_deg"][2], p["station_deg"][2]])
        .zip(
            windows(&p, &arc, sites, p["scan_s"][0])
                .into_iter()
                .zip(windows(&p, &arc, sites, p["scan_s"][0] / 2.)),
        )
    {
        assert_eq!(coarse.len(), fine.len());
        for (a, b) in coarse.iter().zip(fine) {
            for (i, &t) in a.iter().enumerate() {
                assert!((t - b[i]).abs() <= p["guard_s"][0]);
                for dt in [-0.002, 0.002] {
                    assert_eq!(
                        arc.look(s, t + dt).unwrap().elevation_deg > mask,
                        (dt > 0.) == (i == 0)
                    );
                }
            }
        }
    }
    let rotation = mount(&p);
    let axes = Triad::from_rotation(rotation);
    // A −90° body-to-payload rotation about Y puts payload +Z along body +X.
    let body_axes = [[0., 0., -1.], [0., 1., 0.], [1., 0., 0.]];
    for (actual, expected) in axes.0.into_iter().zip(body_axes) {
        for (a, b) in actual.0.into_iter().zip(expected) {
            assert!((a - b).abs() <= 2. * f64::EPSILON);
        }
    }
    let link = radio::Link::new(&p, &arc, sites[1], axes);
    for o in run(&p).options {
        let [rise, set] = o.station;
        let q = o.second.transition.at_epoch(rise).unwrap().attitude;
        let pass = link.pass(o.station, &o.second.transition);
        let expected = [V([1., 0., 0.]), V([0., 1., 0.]), V([0., 0., 1.])]
            .map(|axis| q.rotate(rotation.conjugate().rotate(axis)));
        assert_eq!(pass.geometry(rise).pointing.unwrap().spacecraft.0, expected);
        let short = rise + input(CASES[4].1)["grant_s"][0];
        for (end, bits) in [
            (set, o.offer),
            (o.times[6], o.grant.supported_bits),
            (short, pass.service(short).supported_bits),
        ] {
            let mut epochs = Vec::new();
            let service = pass.observe(end, |t| epochs.push(t));
            assert_eq!(service.supported_bits, bits);
            assert!(epochs.contains(&rise) && epochs.contains(&end));
            for t in epochs {
                let sample = o.second.transition.at_epoch(t).unwrap();
                assert_eq!(sample.attitude, q);
                assert_eq!(
                    sample.rate_inertial_deg_s.vector(),
                    orbital_attitude_slew::V::ZERO
                );
            }
            let n = ((end - rise) / 0.05).ceil() as usize;
            let dt = (end - rise) / n as f64;
            let closed = (0..n)
                .filter(|&i| {
                    let g = pass.geometry(rise + (i as f64 + 0.5) * dt);
                    let sample = link
                        .radio
                        .sample(g, link.policy.minimum_elevation_deg)
                        .unwrap();
                    matches!(sample,Reception::Cn0DbHz(v) if v>=link.clock.closure_c_n0_db_hz)
                })
                .count();
            // This high-margin link has one continuous closure above the mask.
            assert_eq!(closed, n);
            let estimate =
                (closed as f64 * dt - link.policy.acquisition_s) * link.clock.information_rate_bps;
            assert!((bits - estimate).abs() <= 0.002 * link.clock.information_rate_bps);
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
        let dot = |s| {
            t.pointing_at(s, vector(&p["cone_axis"]))
                .unwrap()
                .dot(vector(&p["bright"]))
        };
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
                    assert!(
                        t.pointing_at(s, vector(&p["cone_axis"]))
                            .unwrap()
                            .dot(vector(&p["bright"]))
                            <= limit + 1e-12
                    );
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
    assert_eq!(
        r.summary("deadline"),
        include_str!("../expected/deadline.txt").trim_end()
    );
}
#[test]
fn policy_refusals_keep_their_position() {
    let r = run(&input("dwell_s 700 8 6\nhorizon_s 15000"));
    let text = r.summary("policy");
    assert_eq!(
        text.lines().nth(1),
        Some("east-1 refused collection window")
    );
    assert_eq!(
        text.lines().nth(3),
        Some("east-3 refused downlink no_contact")
    );
    assert_eq!(r.options[r.winner.unwrap()].id, "east-2");
}

#[test]
#[should_panic(expected = "crossing exceeds guard")]
fn guard_must_cover_the_refined_crossing_brackets() {
    run(&input("guard_s 0"));
}

#[test]
fn charge_clips_at_both_bounds_and_keeps_the_first_minimum() {
    // Idle refills to capacity. Each slew drains more than a full battery.
    let drained = run(&input("net_w 3600 -36000 0 0"));
    assert_eq!(drained.options.len(), 3);
    for o in drained.options {
        assert_eq!(o.charge.minimum_soc.actual, 0.);
        assert_eq!(o.limiting_s, o.times[2]);
    }
    // These midpoint windows give exact 10, 8 and 6 s dwells at 5 Wh/s.
    let full = run(&input("net_w 3600 0 -18000 0"));
    assert_eq!(full.options.len(), 3);
    for (o, minimum) in full.options.iter().zip([0.5, 0.6, 0.7]) {
        assert_eq!(o.charge.minimum_soc.actual, minimum);
        assert_eq!(o.limiting_s, o.times[3]);
    }
}

#[test]
#[should_panic(expected = "SymbolRate")]
fn invalid_clock_stops_even_when_all_deadlines_fail() {
    run(&input("clock_sps 0\nsettle_s 20000"));
}
