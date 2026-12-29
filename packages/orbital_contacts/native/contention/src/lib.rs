use orbital_contacts_contention::{
    self as core_lib, Candidate, Contact, Resolution, Rule, Scope, StationKind, Tie, Window,
};
use rustler::{Atom, Binary, Error, NifResult, NifTuple};

rustler::atoms! {station, spacecraft, text, integer, boolean}

// ContactIdentity.sort_key/1 in field order. All binary slices are borrowed
// from the current invocation, and only positions escape the adapter.
#[derive(NifTuple)]
struct Key<'a> {
    start: f64,
    end: f64,
    id: Binary<'a>,
    scenario: Binary<'a>,
    spacecraft_id: Binary<'a>,
    station_id: Binary<'a>,
    window: Binary<'a>,
    provider: Binary<'a>,
    entry: Binary<'a>,
    direction: Binary<'a>,
}
impl Key<'_> {
    fn contact(&self) -> Contact<'_> {
        Contact {
            start: self.start,
            end: self.end,
            id: self.id.as_slice(),
            scenario: self.scenario.as_slice(),
            spacecraft: self.spacecraft_id.as_slice(),
            station: self.station_id.as_slice(),
            window: self.window.as_slice(),
            provider: self.provider.as_slice(),
            entry: self.entry.as_slice(),
            direction: self.direction.as_slice(),
        }
    }
}

type Group = (
    Atom,
    usize,
    Vec<usize>,
    Vec<usize>,
    f64,
    f64,
    (f64, f64, f64, usize, u64),
);

#[rustler::nif(schedule = "DirtyCpu")]
fn group(input: Vec<(Atom, Key<'_>)>) -> NifResult<Vec<Group>> {
    let rows = input
        .iter()
        .map(|(tag, key)| {
            let station_kind = if *tag == text() {
                StationKind::Text
            } else if *tag == integer() {
                StationKind::Integer
            } else if *tag == boolean() {
                StationKind::Boolean
            } else {
                return Err(Error::BadArg);
            };
            Ok(Window {
                contact: key.contact(),
                station_kind,
            })
        })
        .collect::<NifResult<Vec<_>>>()?;
    let groups = core_lib::group(&rows).map_err(|_| Error::BadArg)?;
    Ok(groups
        .into_iter()
        .map(|g| {
            let scope = match g.scope {
                Scope::Station => station(),
                Scope::Spacecraft => spacecraft(),
            };
            let m = g.metrics;
            (
                scope,
                g.ordinal,
                g.members,
                g.duplicates,
                g.start,
                g.end,
                (m.window, m.total, m.overlap, m.peak, m.pairs),
            )
        })
        .collect())
}

type Row<'a> = (Key<'a>, Option<f64>, f64, f64, f64, f64, f64);
type Decision = (Option<usize>, Vec<usize>, Vec<usize>);

#[rustler::nif(schedule = "DirtyCpu")]
fn resolve(input: Vec<Vec<Row<'_>>>, rule: &str, ties: Vec<&str>) -> NifResult<Vec<Decision>> {
    let rule = match rule {
        "highest_score_earliest_start" => Rule::Score,
        "earliest_start_highest_score" => Rule::StartScore,
        "highest_priority_highest_score" => Rule::PriorityScore,
        "highest_priority_earliest_start" => Rule::PriorityStartScore,
        _ => return Err(Error::BadArg),
    };
    let ties = ties
        .into_iter()
        .map(|s| {
            Ok(match s {
                "starts_at_s" => Tie::Start,
                "ends_at_s" => Tie::End,
                "score" => Tie::Score,
                "priority" => Tie::Priority,
                "policy_contact_priority" => Tie::PolicyPriority,
                "command_contact_priority" => Tie::Command,
                "station_reservation_priority" => Tie::Reservation,
                "id" | "contact_id" => Tie::Id,
                _ => return Err(Error::BadArg),
            })
        })
        .collect::<NifResult<Vec<_>>>()?;
    let groups = input
        .iter()
        .map(|group| {
            group
                .iter()
                .map(
                    |(key, start, score, priority, policy, command, reservation)| Candidate {
                        contact: key.contact(),
                        start_rank: *start,
                        score: *score,
                        priority: *priority,
                        policy_priority: *policy,
                        command: *command,
                        reservation: *reservation,
                    },
                )
                .collect()
        })
        .collect::<Vec<_>>();
    Ok(core_lib::resolve(&groups, rule, &ties)
        .map_err(|_| Error::BadArg)?
        .into_iter()
        .map(|r| match r {
            Resolution::Empty => (None, vec![], vec![]),
            Resolution::Selected { selected, deferred } => (Some(selected), deferred, vec![]),
            Resolution::Ambiguous { order, duplicates } => (None, order, duplicates),
        })
        .collect())
}

rustler::init!("Elixir.Orbital.Contacts.ContactPlanning.ContactContention.Native");
