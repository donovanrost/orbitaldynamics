use orbital_astro_gravity::{Coefficients, Field, Outputs};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    // Synthetic monopole, oblateness and tesseral terms. No model files.
    let (mu, radius, x) = (400_000.0, 6400.0, 8000.0_f64);
    let (j2, c22, s22) = (0.001, 0.0002, -0.0003);
    let mut pairs = [[0.0; 2]; 6];
    pairs[0] = [1.0, 0.0];
    pairs[3] = [-j2 / 5.0_f64.sqrt(), 0.0];
    pairs[5] = [c22, s22];
    let field = Field::prepare(
        Coefficients {
            degree: 2,
            order: 2,
            mu_km3_s2: mu,
            radius_km: radius,
            pairs: &pairs,
        },
        Outputs::Both,
    )?;
    let position = [x, 0.0, 0.0];
    let result = field.partials(position)?;
    assert_eq!(result.acceleration, field.acceleration(position)?);

    // Differentiate μ/r + μR²/r⁵ [j(r²-3z²) + c(x²-y²) + 2sxy]
    // on the positive x axis, independently of the harmonic recurrence.
    let j = j2 / 2.0;
    let c = c22 * 15.0_f64.sqrt() / 2.0;
    let s = s22 * 15.0_f64.sqrt() / 2.0;
    let a = mu / x.powi(2);
    let b = a * (radius / x).powi(2);
    let expected = [-a - 3.0 * b * (j + c), 2.0 * b * s, 0.0];
    let gradient = [
        [2.0 * a + 12.0 * b * (j + c), -8.0 * b * s, 0.0],
        [-8.0 * b * s, -a - b * (3.0 * j + 7.0 * c), 0.0],
        [0.0, 0.0, -a - b * (9.0 * j + 5.0 * c)],
    ];
    for (actual, reference) in result.acceleration.into_iter().zip(expected) {
        assert!((actual - reference).abs() < 1e-14 * a);
    }
    for (actual, reference) in result
        .gradient
        .iter()
        .flatten()
        .zip(gradient.iter().flatten())
    {
        assert!((actual - reference / x).abs() < 1e-14 * a / x);
    }
    println!("{result:?}");
    Ok(())
}
