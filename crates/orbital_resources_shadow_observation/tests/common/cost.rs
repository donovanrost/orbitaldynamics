//! Count allocations and time a full assessment including successful readback.
//! Each mixed row starts from a separate provisioned scenario.
use super::{ALLOCS, Ordering, black_box, measure};
use orbital_resources_shadow_observation::{continuity::*, layout::*, *};

pub fn check(mixed: &[Frame], timed: bool) {
    let sizes = [
        size_of::<Continuity>(),
        size_of::<Pending>(),
        size_of::<Release>(),
        size_of::<Withheld>(),
        size_of::<Assessment>(),
    ];
    println!("session / pending / release / withheld / assessment {sizes:?}");
    assert!(sizes[0] <= 128 && sizes[1] <= 512 && sizes[4] <= 512);
    let call = |i: usize| {
        let f = black_box(&mixed[i % mixed.len()]);
        let mut slot = [0; 67];
        slot[..2].copy_from_slice(&[f[15], f[19]]);
        slot[2..].copy_from_slice(&f[SLOT..READ_STATUS]);
        let mut prior = slot;
        prior[58..66].copy_from_slice(&1u64.to_le_bytes());
        prior[66] = 0;
        let high = u64::from_le_bytes(f[HIGH_WATER..HIGH_WATER + 8].try_into().unwrap());
        let read = [
            Read::Verified(slot),
            Read::Absent,
            Read::Torn,
            Read::Corrupt,
        ][f[READ_STATUS] as usize];
        let mut c = Continuity::restart(
            &prior,
            Read::Verified(slot),
            u64::from_le_bytes(slot[58..66].try_into().unwrap()),
            0,
        )
        .unwrap();
        let result = match c.assess(f, read, high).unwrap() {
            Assessment::Complete(d) => d,
            Assessment::Pending(p) => {
                let s = black_box(p.proposal());
                let h = black_box(p.high_water());
                p.verify(Read::Verified(s), h).unwrap().into_decision()
            }
        };
        black_box(result);
    };
    let before = ALLOCS.load(Ordering::Relaxed);
    for i in 0..mixed.len() {
        call(i);
    }
    assert_eq!(ALLOCS.load(Ordering::Relaxed), before);
    if timed {
        for _ in 0..5 {
            println!("restart + assess + conditional verify");
            assert!(measure(call) <= 10_000);
        }
    }
}
