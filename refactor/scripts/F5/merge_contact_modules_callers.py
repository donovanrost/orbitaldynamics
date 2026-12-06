#!/usr/bin/env python3
"""F5: point callers of the four ContactNormalization / three ContactIdentity modules at the
merged Communications.ContactNormalization / Communications.ContactIdentity.
Run from packages/orbital_planning/lib/orbital_dynamics/communications. Re-runnable."""
import re

NORM = 'OrbitalDynamics.Communications.ContactNormalization'
IDENT = 'OrbitalDynamics.Communications.ContactIdentity'


def edit(path, *pairs, regex=()):
    s = open(path).read()
    for a, b in pairs:
        if a not in s and b in s:
            continue  # already applied
        assert a in s, (path, a)
        s = s.replace(a, b)
    for a, b in regex:
        s = re.sub(a, b, s)
    open(path, 'w').write(s)


# --- filter
edit('contact_filter.ex',
     ('  alias OrbitalDynamics.Communications.ContactFilter.ContactNormalization\n',
      f'  alias {IDENT}\n  alias {NORM}\n'),
     ('ContactNormalization.normalize(contact, @unavailable_aliases, @suppressed_directions)',
      'ContactNormalization.normalize(contact, :filter,\n        unavailable_aliases: @unavailable_aliases,\n        type_directions: @suppressed_directions\n      )'),
     ('ContactNormalization.stable_identity_fields()', 'ContactIdentity.stable_identity_fields(:filter)'),
     ('ContactNormalization.contact_spacecraft_id(contact)', 'ContactIdentity.spacecraft_id(contact)'),
     ('ContactNormalization.candidate_id(candidate)', 'ContactIdentity.contact_id_or_nil(candidate)'),
     ('ContactNormalization.contact_id_issue(candidate)', 'ContactIdentity.contact_id_issue(candidate)'),
     ('ContactNormalization.contact_identity_issue(candidate)',
      'ContactIdentity.contact_identity_issue(candidate, ContactIdentity.stable_identity_fields(:filter))'))
edit('contact_filter/station_state.ex',
     ('alias OrbitalDynamics.Communications.ContactFilter.ContactNormalization', f'alias {NORM}'))

# --- contention
s = open('contact_contention.ex').read()
s = s.replace('    ContactNormalization,\n    ContactIdentity,\n', '')
s = s.replace('  alias OrbitalDynamics.Policy.Approval\n', f'  alias OrbitalDynamics.Policy.Approval\n  alias {IDENT}\n  alias {NORM}\n', 1)
s = s.replace('ContactIdentity.stable_identity_fields()', 'ContactIdentity.stable_identity_fields(:contention)')
s = s.replace('ContactIdentity.id_issue(contact)', 'ContactIdentity.contact_id_issue(contact)')
s = s.replace('defp contact_identity_issue(contact), do: ContactIdentity.identity_issue(contact)',
              'defp contact_identity_issue(contact),\n    do: ContactIdentity.contact_identity_issue(contact, ContactIdentity.stable_identity_fields(:contention))')
s = re.sub(r'ContactNormalization\.normalize\(\s*contact,\s*StationCalendarContext\.unavailable_aliases\(\),\s*@default_resolution_priority_fields,\s*@provider_direction_aliases\s*\)',
           'ContactNormalization.normalize(contact, :contention,\n      unavailable_aliases: StationCalendarContext.unavailable_aliases(),\n      numeric_fields: @default_resolution_priority_fields\n    )', s)
assert ':contention,\n      unavailable' in s
open('contact_contention.ex', 'w').write(s)
edit('contact_contention/capacity_demand.ex',
     ('alias OrbitalDynamics.Communications.ContactContention.ContactIdentity', f'alias {IDENT}'))

# --- allocation
edit('contact_allocation.ex',
     ('''OrbitalDynamics.Communications.ContactAllocation.ContactNormalization.normalize(
      contact,
      {@unavailable_aliases, @provider_direction_aliases},
      &Encoding.stringify_keys/1,
      &Encoding.numeric_or_nil/1
    )''', 'ContactNormalization.normalize(contact, :allocation,\n      unavailable_aliases: @unavailable_aliases,\n      direction_aliases: @provider_direction_aliases\n    )'),
     ('OrbitalDynamics.Communications.ContactAllocation.ContactNormalization.normalize_station_calendar_status_fields(',
      'ContactNormalization.normalize_station_calendar_status_fields('),
     ('  alias OrbitalDynamics.Policy.Approval\n', f'  alias OrbitalDynamics.Policy.Approval\n  alias {NORM}\n'),
     ('OrbitalDynamics.Communications.ContactAllocation.ContactIdentity.contact_id(contact)', 'ContactIdentity.contact_id(contact)'),
     ('OrbitalDynamics.Communications.ContactAllocation.ContactIdentity.contact_id_or_nil(contact)', 'ContactIdentity.contact_id_or_nil(contact)'),
     ('OrbitalDynamics.Communications.ContactAllocation.ContactIdentity.contact_spacecraft_id(', 'ContactIdentity.spacecraft_id('))
edit('contact_allocation/allocation_row.ex',
     ('ContactIdentity.contact_spacecraft_id(', 'ContactIdentity.spacecraft_id('),
     ('    ContactIdentity,\n', ''),
     ('  alias Orbital.Artifact.Encoding\n', f'  alias Orbital.Artifact.Encoding\n  alias {IDENT}\n'))
edit('contact_allocation/contact_validation.ex',
     ('    ContactIdentity,\n', ''))
edit('contact_allocation/returned_allocation.ex',
     ('alias OrbitalDynamics.Communications.ContactAllocation.ContactIdentity', f'alias {IDENT}'))
edit('contact_allocation/allocation_summary.ex',
     ('OrbitalDynamics.Communications.ContactAllocation.ContactNormalization.', 'ContactNormalization.'))

# --- link capacity
edit('link_capacity.ex',
     ('  alias OrbitalDynamics.Communications.LinkCapacity.ContactIdentity\n', f'  alias {IDENT}\n'),
     ('  alias OrbitalDynamics.Communications.LinkCapacity.ContactNormalization\n', f'  alias {NORM}\n'),
     ('ContactIdentity.stable_fields()', 'ContactIdentity.stable_identity_fields(:link_capacity)'),
     ('ContactIdentity.contact_id!(contact)', 'ContactIdentity.contact_id(contact)'),
     ('defp contact_identity_issue(contact), do: ContactIdentity.contact_identity_issue(contact)',
      'defp contact_identity_issue(contact),\n    do:\n      ContactIdentity.contact_identity_issue(\n        contact,\n        ContactIdentity.stable_identity_fields(:link_capacity)\n      )'),
     ('ContactIdentity.spacecraft_id(contact)', 'ContactIdentity.spacecraft_id(contact, false)'),
     ('''ContactNormalization.normalize(
      contact,
      station_unavailable_aliases(),
      @provider_direction_aliases
    )''', 'ContactNormalization.normalize(contact, :link_capacity,\n      unavailable_aliases: station_unavailable_aliases(),\n      direction_aliases: @provider_direction_aliases\n    )'),
     ('ContactNormalization.normalized_direction_token(value, @provider_direction_aliases)',
      'ContactNormalization.normalize_direction(value, @provider_direction_aliases)'))
edit('link_capacity/throughput_evidence.ex',
     ('ContactIdentity.contact_id!(contact)', 'ContactIdentity.contact_id(contact)'),
     ('    ContactIdentity,\n', ''),
     )
edit('link_capacity/downlink_requirement.ex',
     ('alias OrbitalDynamics.Communications.LinkCapacity.ContactIdentity', f'alias {IDENT}'),
     ('ContactIdentity.contact_id!', 'ContactIdentity.contact_id'))
for f in ['link_capacity/station_availability.ex', 'link_capacity/summary.ex', 'link_capacity/station_reservation_evidence.ex']:
    edit(f, ('alias OrbitalDynamics.Communications.LinkCapacity.ContactNormalization', f'alias {NORM}'))
