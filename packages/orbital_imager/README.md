# orbital_imager

`Orbital.Imager.Models.Imaging` plans a single global-shutter snapshot per
booking. The spacecraft tracks a geodetic point during collection and readout.
The model checks daylight, elevation, tracking, off-nadir angle, cloud inputs,
nominal disk fit and ground sampling distance (GSD). It predicts required
pointing and sampling geometry. It cannot establish image quality.

The pointing law tracks the prepared site. Physical admission checks the mounted camera axis against that line of sight using the shared spacecraft pose.

## Using the model

Register a capability with the module as the key and a camera configuration
as its value. The [reference manifest](../orbital_mission_reference/priv/studies/reference_imaging.json)
shows all hardware fields in SI units and a sample request. Specify full
frame columns and rows, raw bits per sample, focal length and square pixel
pitch in metres, idle and total imaging watts, and spacecraft pointing limits.
The compression ratio defaults to one.

Requests need `minimum_elevation_deg` and `minimum_target_sun_elevation_deg`.
Optional limits are `maximum_off_nadir_deg`, `maximum_gsd_m`,
`target_radius_km` and `minimum_cloud_free_probability`. The last requires
`cloud_free_probability` in [0, 1]. Supply scheduling utility directly or use
`Imaging.expected_value(priority, probability)`. The planner never retrieves weather.

## Extension points

The only workspace dependency is `orbital_mission_analysis`. Application
environment key `:mission_models` registers the model. Its id is
`mission_analysis.model.imaging` and its manifest name is `imaging`.
`Orbital.Imager.Discovery` supplies conservative block rejection. Dynamic
resources use the model's idle and activity callbacks. See the
[imaging guide](../orbital_mission_analysis/docs/mission_planning/imaging.md)
for the optical derivation, limitations, validation and fleet example.

From the repository root run `tools/test orbital_imager --jobs 1` and
`tools/gate orbital_imager`. Regenerate the independent ray fixture with
`python3 packages/orbital_imager/test/fixtures/geometry.py`.
