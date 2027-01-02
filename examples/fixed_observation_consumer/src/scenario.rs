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

use super::advisory::History;

#[derive(Clone, Copy)]
pub struct Scenario {
    pub physical: Case,
    pub inputs: [&'static str; 2],
    pub history: History,
}
impl Scenario {
    pub fn clean(physical: Case) -> Self {
        Self {
            physical,
            inputs: ["ok"; 2],
            history: History::Clean,
        }
    }
    pub fn catalogue() -> impl Iterator<Item = (&'static str, Self)> {
        include_str!("cases.txt")
            .lines()
            .filter(|line| !line.starts_with('#'))
            .map(|line| {
                let mut fields = line.split_ascii_whitespace();
                let [id, physical, battery, recorder, history] =
                    std::array::from_fn(|_| fields.next().unwrap());
                assert!(fields.next().is_none());
                (
                    id,
                    Self {
                        physical: Case::parse(physical),
                        inputs: [battery, recorder],
                        history: History::parse(history),
                    },
                )
            })
    }
}
