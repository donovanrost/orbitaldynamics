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
binding = Catalog.binding(catalog, "example.battery_binding", "1")
record = Catalog.record(catalog, binding["component"]["id"], binding["component"]["record_revision"])
{:ok, %{"capacity_wh" => 48}} = Components.resolve(binding, record)
```

The [synthetic cell record](priv/examples/circuit_cell.json) includes SOC curves,
pulse temperature conditions and calendar and cycle coefficients.
`Orbital.MissionReference.Design.Cell.configuration!/3` assembles the record,
pack design and study inputs. Its `fidelity_declaration/0` describes the
`equivalent_circuit_v1` variant. See the [runnable comparison](../orbital_mission_analysis/docs/mission_planning/battery_equivalent_circuit.md).

The [synthetic solar cell](priv/examples/solar_cell.json) provides AM0
single-diode parameters, I–V samples and remaining factors at two fluences.
`Orbital.MissionReference.Design.SolarCell.configuration!/3` assembles it
with the installed string layout, channel limits and study conditions.
See [electrical operating points](../orbital_mission_analysis/docs/mission_planning/solar_generation.md#electrical-operating-points).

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

## Adding team components

Copy the [example layer](priv/examples/team_catalog) into a working directory. Edit the
record first. A transcribed or digitized citation may include a measurement with an
article identifier and an optional method of `test` or `inspection`. Use document
origin `internal` for an internal test report. The example uses synthetic data.

From this package run the following command. Start with just the records to obtain
their canonical digests. Enter each digest and revision in the corresponding binding
and rerun the command. Compilation checks model and variant suitability.

```sh
mix orbital.components.validate priv/examples/team_catalog --layer team --namespace sample
```

Pass the same files from any caller-owned store as a map of relative names to binary
contents. Paths have the form `records/*.json`, `bindings/*.json`, or
`documents/<document_id>.<extension>`. Documents may contain arbitrary bytes.
The command-line validator accepts ordinary paths through system directory aliases. It
rejects a symlink at the catalog root or inside the tree and skips dot-prefixed entries.

```elixir
declaration = %{"id" => "team", "namespaces" => ["sample"]}
{:ok, team} = Catalog.layer(files, declaration)
{:ok, snapshot} = Catalog.compose([Catalog.builtin(), team])
record = Catalog.record(snapshot, "sample.battery", "1")
```

Treat returned layers as opaque values. Obtain them through `Catalog.builtin/0` or
`Catalog.layer/2`. Layer ids and namespace segments use lowercase snake case. Each namespace belongs to
one layer, and the built-in layer owns `example`. Bindings can select records from
their own layer or an earlier one. Each record or binding id and revision must be
unique. Retain released bytes and issue a new revision when editing a published item.
Use a new document id for changed document bytes. A design can keep selecting an old
revision alongside newer revisions. The composed digest covers the order, declarations
and exact-byte digests of its layers. Each layer descriptor lists its original members.

Each layer accepts up to 10,000 files and 128 MiB total, with 1 MiB per JSON file and
64 MiB per document. JSON must be UTF-8 with unique object keys and satisfy the record
or binding contract. Validation returns up to 100 located issues. Composition accepts
up to 1,024 layers. Cited documents may stay in the caller's store. A supplied
document must match its declared SHA-256. Evidence distinguishes `verified` bytes,
a pinned digest with bytes `not_supplied`, and an `unpinned` citation. Curation
is `reviewed` when the record names both the reviewer and review date.

Caller layers default to `restricted` distribution and can declare `public` explicitly.
Treat compilation and fidelity outputs from caller layers as private engineering evidence.
They can contain values, source notes, article identifiers and locators. Distribution
metadata records intent. The application controls storage, access and publication.
The checked-in catalog report generator always uses the bundled layer.

## Tests

From the repository root, run `tools/test --jobs 1 orbital_components` and
`tools/gate --affected`.

## Spacecraft designs

Revision snapshots store the original designs and operating conditions in
`inputs.hardware`, alongside the selected records and bindings, their layer
origins, the catalog dataset descriptor, static hardware and payload ownership.
Only the selected entries travel with the snapshot. This includes their facts
and provenance, so review them before sharing a team design. Source documents
stay outside the snapshot. Replay checks their recorded references and cannot
recheck the original document bytes. Changes to the installed catalog do not
affect a sealed baseline. See the [reference workflow](../orbital_mission_reference/README.md#catalog-assembled-hardware).

A [complete example](priv/examples/spacecraft_design.json) installs two identical battery
packs, a body-mounted solar panel, three orthogonal wheels and an illumination mirror.
Instance order fixes the ordering of wheel axes, capacities and torque limits. Each binding
pin includes its revision and canonical JSON SHA-256. The binding identifies the exact
component revision and record digest. The compiler rejects unsupported variants, incorrect
units, repeated or unused inputs, and parameters that shadow a bound value. Use a sourced
design parameter for hardware configuration and a sourced study condition for operating state. Its unit applies to the supplied
scalar or homogeneous subtree. Omit the unit for choice strings and mixed-unit configurations such as declared
generation or event search. Mounting vectors use the planner body frame and must have unit length within 1e-10.
Three or more wheel axes must span that frame. Supply the signed symmetric 3×3
`inertia_tensor_kg_m2` in kg.m2 and one initial momentum per installed wheel.
The optional unitless choice `policy.allocation` selects `pseudoinverse` (default)
or `minimax`. Omit its unit and supply its source.

The [conditioned design](priv/examples/conditioned_spacecraft_design.json) adds
a power conditioner and uses the continuous terminal ratings on the second
battery revision. The two 24 W charge ratings and the 80% charge regulator
allow 60 W from the bus. The two 48 W discharge ratings and 75% discharge
regulator can deliver 72 W. Its 160 W array input limit and 90% conversion
give a 144 W maximum solar contribution to the bus. The design declares cell efficiencies. The study selects maximum depth of discharge to derive its reserve. See the [planning power model](../orbital_mission_analysis/docs/mission_planning/solar_generation.md#power-conditioning-and-storage-limits).

In an application that includes the reference planner, compile the design once and instantiate it for each study.

```elixir
alias Orbital.Components.Catalog
alias Orbital.MissionReference.Design
load = fn name ->
  Application.app_dir(:orbital_components, "priv/examples/#{name}.json")
  |> File.read!() |> Catalog.decode!()
end
{:ok, compiled} = Design.compile(load.("spacecraft_design"), Catalog.snapshot!())
{:ok, study} = Design.instantiate(compiled, load.("spacecraft_conditions"))
```

The compilation records the design digest, catalog dataset, selected pins, dry-mass budget digest and origins of hardware values. The study adds initial state, loads, environment and policy. Each category maps input names to sourced values. Supply a unit for numeric inputs. For example, `initial_state.initial_wh` uses Wh and `loads.phase_load_w` uses W for every entry in the phase map. A study-binding report records the conditions digest and the path to each supplied value. For a reserve computed from depth of discharge, the origin carries both the study `condition` and a `derived` object. Its `rule` names the calculation and its `hardware_path` locates installed capacity in the compilation provenance. A temperature envelope in kelvin can identify a selected measurement taken outside the study range. It also identifies used facts whose measurement temperature is unavailable.

Pass designs and conditions under matching asset ids in the attitude study's `spacecraft_designs` and `operating_conditions` maps. Pass the catalog snapshot in the planner options. The compiler supplies dry mass, resource rows and the design's payloads. The mission retains scheduling budgets. The report embeds hardware and study-binding evidence under `design_provenance`. [Example conditions](priv/examples/spacecraft_conditions.json)

### Dry mass

Every instance pins one `components.mass_properties` binding selecting a positive per-unit mass in kilograms and declares a maturity category. This includes units with several behavior bindings and parts used only for their mass. Installed basic mass is quantity times the selected statistic. Each allowance supplies either kilograms or a fraction of total basic equipment mass. Apply the sourced category growth fraction to each equipment and allowance row. Predicted dry mass is the sum of basic masses and growth. System margin is a separate fraction of predicted dry mass. The budget preserves the source, selected statistic, record digest and pin for each equipment contribution.

The reference example uses 5% equipment growth for off-the-shelf parts, 10% for minor modifications and 20% for new developments. These fractions follow ESA R-M1-4 (R-M1-41, R-M2-42 as printed, and R-M1-43). Its 20% system margin applies after equipment growth under R-M1-1 and R-M1-2. The synthetic harness allowance uses basic equipment mass as its denominator. ESA defines its own harness minimum against nominal dry mass. Programs using AIAA S-120A can supply their chosen maturity and subsystem fractions in the policy. The report labels the ESA-style multiplicative system margin explicitly. [ESA margin philosophy, §2.1.1](https://sci.esa.int/documents/34375/36249/1567260131067-Margin_philosophy_for_science_assessment_studies_1.3.pdf)

The regression reproduces the ECHO service module at the displayed precision of 544.81 kg. For the payload module, the displayed basic masses and growth sum to 827.19 kg. The published total is 827.18 kg. Both calculations agree to within one hundredth of a kilogram after applying the system margin and rounding. [ESA ECHO CDF presentation, slide 14](https://sci.esa.int/documents/34944/36626/1567258949049-ECHO_CDF_external_final_presentation.pdf)

### Compilation cost

Warm medians on an Apple M1, in microseconds, from 31 measured calls after warm-up. The mass column measures the roll-up with resolved pins and is included in hardware compilation time.

| Bundled design | Previous combined compile | Hardware compile | Instantiate | Mass |
| --- | ---: | ---: | ---: | ---: |
| Reference | 1,168 | 1,322 | 240 | 7 |
| Power conditioner | 1,531 | 1,933 | 295 | 8 |
| Recorder | 193 | 363 | 14 | 2 |
| Propulsion | 1,057 | 1,284 | 52 | 5 |

Expanding 1,000 assets with the reference design took 0.686 s, down from 3.103 s (five measured expansions after warm-up). Each expansion now reuses the compilation and fidelity digest across assets with the same design content. Resolving each installed record once also shares validation and hashing between its behavior and mass bindings.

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

## Rated arrays and equipment loads

The [rated design](priv/examples/rated_spacecraft_design.json) pairs with
[sourced operating conditions](priv/examples/rated_spacecraft_conditions.json).
A photovoltaic binding selects cell-area or assembly-area efficiency and its
AM0 measurement conditions. A `components.electrical_load` binding maps state
names to per-unit DC input power facts in watts. For example, the radio draws
8 W receiving and 28 W transmitting. Giving it 75% receive time and 25%
transmit time adds 13 W to the reflecting mode. Its RF output rating is a
separate physical quantity.

## Solar drive installation

The [drive record](priv/catalog/records/drive.json) and [binding](priv/catalog/bindings/drive.json)
supply reusable joint limits. Add the [example instance](priv/examples/drive_instance.json)
to the reference design, then set the panel mount's `drive` to `motor`.
Each installation has one or two ordered joint axes. See the
[installation and replay guide](../orbital_mission_analysis/docs/mission_planning/solar_generation.md#installation-and-replay).
