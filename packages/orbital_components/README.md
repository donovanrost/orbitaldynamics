# orbital_components

This package stores attributed measurements of spacecraft parts and selects numeric
parameters for planning models. A record describes one orderable variant. Its
namespaced id identifies the part and its record revision identifies the curated
description. Each cited document has its own revision. A family name groups related
variants without inheriting their facts.

## Reading the bundled catalog

```elixir
alias Orbital.Components
alias Orbital.Components.Catalog

catalog = Catalog.load!()
binding = Map.fetch!(catalog.bindings, "example.battery_binding")
record = Map.fetch!(catalog.records, binding["component"]["id"])
{:ok, %{"capacity_wh" => 48}} = Components.resolve(binding, record)
```

The [example battery](priv/catalog/records/battery.json) attributes rated charge and
voltage to rows in its [source document](priv/catalog/documents/battery_sheet.md).
Its energy fact lists those two inputs and the curator's calculation. The
[binding](priv/catalog/bindings/battery.json) selects that energy for the
battery model. The design supplies initial energy, reserve, efficiencies, loads
and generation when it prepares the model.

## Contracts and extension points

- `Orbital.Components.Record` and `Orbital.Components.Binding` expose the standard
  artifact `validate/1`, `issues/1` and `json_schema/0` functions. Use the same
  contracts for caller-supplied JSON maps. `Catalog.decode!/1` rejects duplicate
  object keys when decoding source bytes.
- Use a new lower-snake-case kind for a new category. Give each fact a stable
  key and a unit-free property name. Distinct operating conditions get distinct
  fact ids even when their property names match.
- A transcribed or digitized fact cites a document and a locator. A derived
  fact names input facts and a method. An assumed fact requires a basis. One
  citation covers a whole curve and its conditions. Split observations with
  different sources into separate facts. For documents without a published
  revision, use the explicit revision label `undated`.
- A quantity holds either a single value or any ordered subset of min, typ and
  max. With a single value, absolute tolerance uses the stated unit and
  relative tolerance is a fraction (0.02 means 2%). Text, booleans and two-axis
  curves can also be recorded. Curves have strictly ordered x coordinates.
- The [unit vocabulary](priv/units.txt) lists accepted case-sensitive codes.
  Codes use UCUM syntax where applicable. Catalog-specific codes such as `dBi`
  carry no declared UCUM equivalence. Add a code there to extend it. Preserve vendor notation in `printed_unit`.
  Bindings select a numeric statistic using exact unit agreement. Conversion,
  interpolation and applying tolerances are decisions for model authors.
- Bindings have their own revision and name the target model id and variant.
  `Components.resolve/2` checks the record id, revision and canonical JSON
  SHA-256 (`Record.digest/1`) and returns the selected parameters. Failures
  return `{:error, issues}` with paths. Model-specific input validation runs
  in the target model.
- `Catalog.dataset/0` identifies the collection of exact JSON and source
  document bytes. Formatting changes affect this collection digest. Bundled
  documents are synthetic and their recorded SHA-256 hashes are verified on
  load. Bundled document ids are catalog-wide file names under `documents/`.
  Each file must be cited with its SHA-256 and may be shared by several parts.
  A hash on a caller-supplied document identifies the expected bytes;
  checking those bytes requires access to the original document.

## Tests

From the repository root, run `tools/test --jobs 1 orbital_components` and
`tools/gate --affected`.

## Spacecraft designs

A [complete example](priv/examples/spacecraft_design.json) installs two identical battery
packs, a body-mounted solar panel, three orthogonal wheels and an illumination mirror.
Instance order fixes the ordering of wheel axes, capacities and torque limits. Each binding
pin includes its revision and canonical JSON SHA-256. The binding identifies the exact
component revision and record digest. The compiler rejects unsupported variants, incorrect
units, repeated or unused inputs, and parameters that shadow a bound value. Use a sourced
parameter for operating state or a model assumption. Its unit applies to the supplied
scalar or homogeneous subtree. Omit the unit for choice strings and mixed-unit configurations such as declared
generation or event search. Mounting vectors use the planner body frame, whose axes
are the principal axes of `principal_moments_kg_m2`, and must have unit length within 1e-10.

From an application that includes the reference planner:

```elixir
alias Orbital.Components.Catalog
snapshot = Catalog.snapshot!()
design = :orbital_components |> Application.app_dir("priv/examples/spacecraft_design.json")
         |> File.read!() |> Catalog.decode!()
{:ok, %{hardware: hardware, evidence: evidence}} =
  Orbital.MissionReference.Design.compile(design, snapshot)
```

The hardware map contains reference planning resource rows and payload configurations.
The compilation artifact records the design digest, catalog dataset descriptor, selected
records and bindings, and the origin of each configuration value. Provenance keys address
hardware paths. Source paths starting with `$` address the input design, and `$snapshot`
addresses its resolved catalog. Fact unit indices are one-based. The hardware digest
stays stable when an unrelated component is added. The compilation digest changes because
it includes the exact catalog dataset.

To consume a design, add it under the asset id in the attitude study's `spacecraft_designs`
map and pass `catalog_snapshot: snapshot` to `Orbital.MissionReference.Attitude.Reference.run!/3`.
Omit that asset's authored resource row list and any payload entries supplied by the design.
The study supplies the integration settings and the mission supplies dry mass and scheduling
budgets. The report retains both source manifests and embeds the compilation in
`design_provenance` for each designated asset.

## Component fidelity reports

The [catalog report](../../docs/component_fidelity_report.md) lists each pinned part's selected
facts, derivation inputs, measurement conditions and unused facts. Each model variant declares
its binding parameters and omissions. A match on a property or condition identifies related
record data. Model accuracy is assessed separately in the
[model validation report](../../docs/model_validation_report.md).

Use `Orbital.Components.Fidelity.catalog(snapshot, declarations)` with model declarations from
`Orbital.MissionReference.Design.fidelity_declarations/0` or your own integration. A successful
reference design compilation also returns `:fidelity`, with installed quantities, a digest of
the compilation and sources for authored binding parameters. Study results embed this report
and its digest under each asset in `design_provenance`.

Run `mix orbital.mission.component_fidelity` from `packages/orbital_mission_reference` to
regenerate the catalog index and its [JSON artifact](../../docs/component_fidelity_report.json).
