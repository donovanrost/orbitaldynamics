# orbital_transceiver

Plan a one-way RF service between a spacecraft and a geodetic terminal.
The plugin registers `Orbital.Transceiver.Models.Transceiver` as
`mission_analysis.model.transceiver` (short name `transceiver`) through
`:mission_models`. It depends on `orbital_link` and `orbital_mission_analysis`.

The optional hardware vector `antenna_boresight_body` declares a tilted antenna. The default follows payload +Z. Physical admission and credited contact samples use the profile rotation before applying the steering cone.

Use a surface site as the request subject and a spherical scene as the
context. The [example design](../orbital_mission_reference/priv/transceiver/design.json)
binds the [radio facts](../orbital_mission_reference/priv/transceiver/catalog/documents/spec.md)
and sets the maximum residual look angle. For each request merge the
`common` block of the [terminal file](../orbital_mission_reference/priv/transceiver/terminal.json)
with either `receive` or `transmit`. Direction is relative to the spacecraft. Group every request into a study
[`contact_plan`](../orbital_mission_analysis/docs/mission_planning/transceiver.md#allocating-continuous-and-pass-based-links) for periodic volume or duration targets and antenna limits.

- Receive writes the booked information rate to the recorder.
- Transmit with `from_storage: true` reserves the recorder read port.
  Set it to false to model a broadcast that consumes only service time and power.

`Budget` prepares the fixed operating point, `Discovery` screens blocks,
and the model evaluates link closure and supplies nadir pointing and mode loads.
The [planning guide](../orbital_mission_analysis/docs/mission_planning/transceiver.md)
gives the equations, units, limitations and a reproducible fleet example.
The hardware and terminal are synthetic. The library makes no network requests.

From the repository root run `tools/test --jobs 1 orbital_transceiver`.
Regenerate the independent numerical fixture with
`python3 packages/orbital_transceiver/test/fixtures/budget.py`.
