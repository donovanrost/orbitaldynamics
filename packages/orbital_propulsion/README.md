# Spacecraft propulsion

Compile a pinned spacecraft design once to obtain its dry-mass budget and named vacuum operating points. Instantiate it with study conditions to allocate propellant. The catalog includes synthetic chemical, electric and tank records with per-fact source locations.

```elixir
alias Orbital.Components.Catalog
alias Orbital.Propulsion

design = Application.app_dir(:orbital_components, "priv/examples/propulsion_spacecraft_design.json")
         |> File.read!() |> JSON.decode!()
conditions = Application.app_dir(:orbital_components, "priv/examples/propulsion_spacecraft_conditions.json")
             |> File.read!() |> JSON.decode!()
{:ok, compiled} = Propulsion.compile(design, Catalog.load!())
{:ok, %{system: system, evidence: evidence}} = Propulsion.instantiate(compiled, conditions)
{:ok, point} = Propulsion.operating_point(system, "bol")
spacecraft = Propulsion.spacecraft(system, area_m2: 2, drag_coefficient: 2.2)
```

Each member selects a thruster instance and an exact binding. Optional zero-based `indices` select individual units. Mounting axes point in the direction of spacecraft thrust in body coordinates. A mode sums thrust vectors and divides their resultant magnitude by total mass flow and standard gravity to obtain effective Isp. Opposing units with a resultant below or equal to one trillionth of scalar thrust are rejected. A sourced mode efficiency scales delivered force at the same flow. The resultant axis informs spacecraft pointing. The caller chooses the burn direction in the trajectory frame.

The single tank holds a declared load. Each reserve has a name, source and a basis of `kg` or `fraction_of_max_load`. The spacecraft passed to a propagator carries reserves as inert mass, so they contribute to wet mass and cannot be burned. The study records the tank loading, reserves and available volume. Dry mass defaults to the budget’s `with_system_margin` total. Set the sourced condition `policy.dry_mass_basis` to `predicted` or `basic` to use one of those totals. Its evidence identifies the design, catalog, selected hardware pins, fact statistics, units, conditions and sources.

Distinct pinned ratings can represent different phases or fixed power settings. The model does not simulate blowdown, power throttling, pulse trains, tank mixing or induced torque. See the [catalog fidelity report](../../docs/component_fidelity_report.md). Run `tools/test --jobs 1 orbital_propulsion` from the repository root.
