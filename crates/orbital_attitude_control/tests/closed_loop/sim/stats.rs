use super::{Noise, Scenario};

pub(super) fn seeds() -> impl Iterator<Item = u64> {
    let mut stream = Noise(Scenario::default().seed);
    std::iter::once(stream.0)
        .chain(std::iter::repeat_with(move || stream.next()))
        .take(COUNT)
}

pub(super) const COUNT: usize = 256;

pub(super) fn distribution(label: &str, values: impl Iterator<Item = f64>) {
    let mut v: Vec<_> = values.collect();
    assert_eq!(v.len(), COUNT);
    v.sort_by(f64::total_cmp);
    // Invert equal-tailed Binomial(256, p) tests. Infinity denotes a censored time.
    print!(" {label}");
    for i in [128, 112, 145, 244, 236, 251, 256] {
        print!(" {:.8e}", v[i - 1]);
    }
    print!(" {}", v.iter().filter(|x| x.is_infinite()).count());
}

pub(super) fn wilson(passed: usize) -> (f64, f64) {
    let n = COUNT as f64;
    let p = passed as f64 / n;
    let z = 1.959963984540054;
    let correction = z * z / n;
    let center = p + correction / 2.;
    let half = z * ((p * (1. - p) + correction / 4.) / n).sqrt();
    let lower = (center - half) / (1. + correction);
    let upper = (center + half) / (1. + correction);
    (lower, upper)
}
