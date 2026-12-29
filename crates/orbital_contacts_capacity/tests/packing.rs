use orbital_contacts_capacity::{pack, Error, Group, Member, Source};

fn ids(text: &str) -> Vec<&[u8]> {
    text.split(',')
        .filter(|s| *s != "-")
        .map(str::as_bytes)
        .collect()
}

fn number(text: &str) -> Option<f64> {
    (text != "-").then(|| text.parse().unwrap())
}

#[test]
fn ground_vectors() {
    let cases = include_str!("../../../packages/orbital_contacts/test/fixtures/capacity.txt");
    for line in cases.lines().filter(|s| !s.starts_with('#')) {
        let fields: Vec<_> = line.split_whitespace().collect();
        let members = fields[2]
            .split(',')
            .map(|entry| {
                let mut parts = entry.split(':');
                Member {
                    id: parts.next().unwrap().as_bytes(),
                    capacity: number(parts.next().unwrap()).unwrap(),
                    demand: number(parts.next().unwrap()),
                }
            })
            .collect();
        let group = Group {
            members,
            selected: ids(fields[3]),
            deferred: ids(fields[4]),
        };
        let result = pack(std::slice::from_ref(&group), number(fields[1])).unwrap();
        let p = &result[0];
        for (positions, expected) in [&p.retained, &p.promoted, &p.limited]
            .into_iter()
            .zip(&fields[5..8])
        {
            assert_eq!(
                positions
                    .iter()
                    .map(|&i| group.members[i].id)
                    .collect::<Vec<_>>(),
                ids(expected),
                "{line}"
            );
        }
        for (actual, expected) in [p.capacity, p.used, p.unused].into_iter().zip(&fields[8..]) {
            assert_eq!(
                actual.to_bits(),
                number(expected).unwrap().to_bits(),
                "{line}"
            );
        }
        match fields[0] {
            "policy" => assert_eq!(
                p.requirements,
                [
                    (0.125, Source::Default),
                    (0.25, Source::Explicit),
                    (0.125, Source::Default)
                ]
            ),
            "fallback" => assert_eq!(
                p.requirements,
                [
                    (0.75, Source::Station),
                    (0.5, Source::Station),
                    (0.0, Source::Explicit)
                ]
            ),
            _ => {}
        }
    }
}

#[test]
fn invalid_batch_is_atomic() {
    let m = Member {
        id: b"\xff",
        capacity: 1.0,
        demand: None,
    };
    let good = Group {
        members: vec![m],
        selected: vec![m.id],
        deferred: vec![],
    };
    let check = |bad| pack(&[good.clone(), bad], None).unwrap_err();
    let mut bad = good.clone();
    bad.deferred.push(m.id);
    assert_eq!(check(bad), Error::RepeatedAttempt(1, 0));
    let mut bad = good.clone();
    bad.members.push(m);
    assert_eq!(check(bad), Error::DuplicateMember(1, 1));
    let mut bad = good.clone();
    bad.members.clear();
    assert_eq!(check(bad), Error::EmptyGroup(1));
    for v in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY, 0.0, -0.1, 1.1] {
        assert_eq!(pack(&[], Some(v)), Err(Error::InvalidDefault));
        let mut bad = good.clone();
        bad.members[0].capacity = v;
        assert_eq!(check(bad), Error::InvalidCapacity(1, 0));
        if v != 0.0 {
            let mut bad = good.clone();
            bad.members[0].demand = Some(v);
            assert_eq!(check(bad), Error::InvalidDemand(1, 0));
        }
    }
}
