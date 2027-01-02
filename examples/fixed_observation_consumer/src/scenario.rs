//! Physical and recorded input selections for the fixed profile.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Case {
    Nominal,
    Exact,
    Lapse,
    Expired,
    Stale,
    Fix,
    Rate,
    Before,
    Overflow,
    Sim,
    Faults,
    Outage,
    Partial,
    Future,
    Arrival,
    Swapped,
    OffGrid,
    Hidden,
    Off,
}
impl Case {
    pub fn parse(name: &str) -> Self {
        match name {
            "nominal" => Self::Nominal,
            "exact" => Self::Exact,
            "lapse" => Self::Lapse,
            "expired" => Self::Expired,
            "stale" => Self::Stale,
            "fix" => Self::Fix,
            "rate" => Self::Rate,
            "before" => Self::Before,
            "overflow" => Self::Overflow,
            "sim" => Self::Sim,
            "faults" => Self::Faults,
            "outage" => Self::Outage,
            "partial" => Self::Partial,
            _ => panic!("unsupported case"),
        }
    }
}
