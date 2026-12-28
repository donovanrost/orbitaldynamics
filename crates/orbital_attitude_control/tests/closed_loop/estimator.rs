use crate::policy::{Message, T};
pub use mekf::{Event, Output, Packet, RATE};
use orbital_attitude_control::{estimator as mekf, Vector};
use std::array::from_fn;
#[derive(Clone)]
pub struct Host;
impl mekf::Sqrt for Host {
    fn sqrt(x: f64) -> f64 {
        x.sqrt()
    }
}
pub type Filter = mekf::Filter<Host>;
#[path = "estimator/monitor.rs"]
pub mod monitor;
