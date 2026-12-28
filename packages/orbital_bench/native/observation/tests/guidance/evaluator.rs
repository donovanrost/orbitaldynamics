pub use orbital_bench_observation::guidance::*;
pub struct Math;
impl nav::Sqrt for Math {
    fn sqrt(x: f64) -> f64 {
        x.sqrt()
    }
}
pub type Table = orbital_bench_observation::guidance::Table<Math>;
