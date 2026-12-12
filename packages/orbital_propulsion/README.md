# Spacecraft propulsion

Compile a pinned spacecraft design once to obtain the pool masses and named vacuum operating points. The catalog includes synthetic chemical, electric and tank records with per-fact source locations.

```elixir
alias Orbital.Components.Catalog
alias Orbital.Propulsion

design = Application.app_dir(:orbital_components, "priv/examples/propulsion_spacecraft_design.json")
         |> File.read!() |> JSON.decode!()
{:ok, %{system: system, evidence: evidence}} = Propulsion.compile(design, Catalog.load!())
{:ok, point} = Propulsion.operating_point(system, "bol")
spacecraft = Propulsion.spacecraft(system, area_m2: 2, drag_coefficient: 2.2)
```

Each member selects a thruster instance and an exact binding. Optional zero-based `indices` select individual units. Mounting axes point in the direction of spacecraft thrust in body coordinates. A mode sums thrust vectors and divides their resultant magnitude by total mass flow and standard gravity to obtain effective Isp. Opposing units with a resultant below or equal to one trillionth of scalar thrust are rejected. A sourced mode efficiency scales delivered force at the same flow. The resultant axis informs spacecraft pointing. The caller chooses the burn direction in the trajectory frame.

The single tank holds a declared load. Each reserve has a name, source and a basis of `kg` or `fraction_of_max_load`. The spacecraft passed to a propagator carries reserves as inert mass, so they contribute to wet mass and cannot be burned. Compilation records the physical dry mass, tank rating, reserves and optional free volume. Its evidence identifies the design, catalog, selected hardware pins, fact statistics, units, conditions and sources.

Distinct pinned ratings can represent different phases or fixed power settings. The model does not simulate blowdown, power throttling, pulse trains, tank mixing or induced torque. See the [catalog fidelity report](../../docs/component_fidelity_report.md). Run `tools/test --jobs 1 orbital_propulsion` from the repository root.
