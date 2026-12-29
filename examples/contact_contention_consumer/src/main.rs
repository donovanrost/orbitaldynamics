use orbital_contacts_capacity::{Group, Member, pack};
use orbital_contacts_contention::{
    Candidate, Contact, Resolution, Rule, Scope, Tie, Window, group, resolve,
};
fn main() {
    let inputs = [
        ("a", "s", 0., 1.),
        ("b", "s", 1., 3.),
        ("c", "s", 2., 2.),
        ("d", "t", 3., 4.),
    ];
    let rows = inputs.map(|(id, station, start, _)| Window {
        contact: Contact {
            id: id.as_bytes(),
            station: station.as_bytes(),
            spacecraft: b"sat",
            start,
            end: 5.,
            ..Default::default()
        },
        station_kind: Default::default(),
    });
    let groups = group(&rows).unwrap();
    assert_eq!(groups.len(), 2);
    assert_eq!(groups[0].scope, Scope::Station);
    assert_eq!(groups[1].scope, Scope::Spacecraft);
    let choices: Vec<Vec<_>> = groups
        .iter()
        .map(|g| {
            g.members
                .iter()
                .map(|&i| {
                    let contact = rows[i].contact;
                    Candidate {
                        contact,
                        score: inputs[i].3,
                        ..Default::default()
                    }
                })
                .collect()
        })
        .collect();
    let decisions = resolve(&choices, Rule::Score, &[Tie::Start, Tie::Id]).unwrap();
    assert_eq!(
        decisions[1],
        Resolution::Selected {
            selected: 3,
            deferred: vec![1, 2, 0]
        }
    );
    let Resolution::Selected { selected, deferred } = &decisions[0] else {
        panic!("ambiguous station")
    };
    let id = |i: usize| choices[0][i].contact.id;
    let station = Group {
        members: choices[0]
            .iter()
            .map(|c| Member {
                id: c.contact.id,
                capacity: 0.5,
                demand: Some(0.25),
            })
            .collect(),
        selected: vec![id(*selected)],
        deferred: deferred.iter().copied().map(id).collect(),
    };
    let result = pack(&[station], None).unwrap();
    assert_eq!(result[0].retained, [1]);
    assert_eq!(result[0].promoted, [2]);
    assert_eq!(result[0].limited, [0]);
    assert_eq!(result[0].unused, 0.);
}
