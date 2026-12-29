use orbital_contacts_capacity::{Group, Member, pack};

fn main() {
    let member = |id, demand| Member {
        id,
        capacity: 0.5,
        demand: Some(demand),
    };
    let ground = Group {
        members: vec![
            member(b"primary", 0.25),
            member(b"secondary", 0.25),
            member(b"overflow", 0.25),
        ],
        selected: vec![b"primary"],
        deferred: vec![b"secondary", b"overflow"],
    };
    let competing = Group {
        members: vec![member(b"small", 0.125), member(b"large", 0.75)],
        selected: vec![b"large"],
        deferred: vec![b"absent", b"small"],
    };
    let result = pack(&[ground, competing], None).unwrap();
    let a = &result[0];
    assert_eq!(a.retained, [0]);
    assert_eq!(a.promoted, [1]);
    assert_eq!(a.limited, [2]);
    assert_eq!((a.used, a.unused), (0.5, 0.0));
    let b = &result[1];
    assert_eq!(b.first_allocated(), Some(0));
    assert_eq!(b.promoted, [0]);
    assert_eq!(b.limited, [1]);
    assert!(!b.all_fit());
    assert_eq!((b.used, b.unused), (0.125, 0.375));
}
