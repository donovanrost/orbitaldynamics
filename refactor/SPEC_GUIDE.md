# Spec guide: declare an artifact once

Audience: C2 reviewers first, then the agents converting artifacts (C5a-g). The code is in
`packages/orbital_artifact/lib/orbital/artifact/spec*` (namespace
`Orbital.Artifact.Spec`).

## Design

One module per artifact declares its fields. The validator, the JSON Schema and the
`Artifact.Contract` registry entry are derived from that declaration. Only cross-field and
replay invariants stay hand-written, as a plain function.

```elixir
defmodule Orbital.Foo.Report do                       # beside its producer
  use Orbital.Artifact.Spec,
    contract: "foo_report.v1", family: "foo_report", version: 1,
    nested_contracts: ["bar_report.v1"]               # optional, see Options

  alias Orbital.Foo.Producer

  schema_contract_field()                             # const "foo_report.v1", required
  field :id, :stable_id, required: true
  field :status, enum({Producer, :capabilities, [], :statuses}), required: true
  field :counts, map_of(integer(min: 0), keys: {Producer, :capabilities, [], :statuses})
  field :bar, contract("bar_report.v1")               # validated by the registered contract
  field :rows, list_of(nested(Orbital.Foo.Row)), required: true
  field :window, :object, required: true do          # inline object
    field :starts_at_s, :number, required: true
    field :ends_at_s, :number, required: true
  end
  model_limits {Producer, :known_limits, []}          # must equal the producer's limits

  def semantic_checks(report, path) do                # optional; plain function
    if report["window"]["ends_at_s"] < report["window"]["starts_at_s"],
      do: [issue("#{path}.window", "ends_at_s must not precede starts_at_s")],
      else: []
  end
end
```

### Types (`Spec.Types`, imported by `use`)

| declaration | validates | JSON Schema |
|---|---|---|
| `:string` | binary, valid UTF-8 | `{"type":"string"}` |
| `:stable_id` | string matching the stable-id pattern | string + `pattern` |
| `:integer`, `:number` | `is_integer` / `is_number` (BEAM floats are always finite) | `integer`/`number` + `minimum`/`maximum` |
| `:boolean` | boolean | `boolean` |
| `:map` / `:list` | any object / any proper list | `{"type":"object"}` / `{"type":"array"}` |
| `:json_term` | anything | `{}` |
| `enum(vocab)` | string in the vocabulary | string + `enum` |
| `list_of(t)` | proper list of `t` (`min:`/`max:` count) | `array` + `items` |
| `map_of(t, keys: vocab)` | object whose values are `t`, keys in vocab | `additionalProperties`, `propertyNames` |
| `vector(n)` | list of `n` numbers | number array, `minItems = maxItems = n` |
| `one_of([t])` | any alternative | `oneOf` |
| `nested(Mod)` | object per another spec/fragment (incl. its semantic checks) | the spec's inline schema |
| `contract("x.v1")` | object validated by that contract, resolved through `Artifact.Catalog` at validation time | `{"type":"object"}` |
| `:object` + `do` block | inline object | object with `properties`/`required` |

Scalar constraints: `integer(min: 0)` or `field :n, :integer, min: 0`. Same for `max:`,
`pattern:`, `const:`, `const_message:`, `closed:` (objects), `keys:` (maps).

### Field options

`required: true | :standalone | false` (default false). `:standalone` = required only when the
spec is validated as the contract itself, not when embedded through `nested/1`. This
is how a row spec carries `schema_contract` as a required property while the parent's rows omit it.
`nullable: true` adds `null` to the exported `type` (and the validator accepts it);
optional fields always accept `nil`/`:null`; a required field accepts them only if `nullable: true`.
`description:` -> schema `description`. `schema: %{...}` merges raw keywords into the field's
schema (`format`, `exclusiveMinimum`, `dependentRequired`, ...; exported, not enforced).
`message:` replaces the text of issues reported on the field itself (type/range errors; not "is required").
`const:` replaces the type checks: any other value is `must equal <const>` (or `const_message:`).

### `use` options

`contract:`, `family:`, `version:` (the legacy registry entry's `schema_contract`,
`artifact_family`, `schema_version`). `fragment: true` = nested object, not a contract (no
registry entry, no `validate/2`). `nested_contracts:` = the names exported under `nested_contracts`
and `$defs`; defaults to `contract/1` and `nested/1` references, set it explicitly to keep a
legacy list. (`catalog:` = test-only override of the resolver; production specs never set it.)
`closed: true` = reject undeclared keys (`additionalProperties: false`).
`schema_keywords:` = keywords merged into the object schema (`allOf`, `anyOf` conditions
that cannot be derived).

### Catalogues: where a spec is registered (C3)

Each package that owns artifacts has one catalogue module implementing
`Orbital.Artifact.Catalog` (`contract_modules/0` lists the package's contract modules:
specs, `Spec.Group`s, legacy contract modules) and registers it in its `mix.exs`:

    def application do
      [extra_applications: [:logger],
       env: [artifact_catalogs: [Orbital.OrbitData.ArtifactCatalog]]]
    end

Same pattern as `:propagator_backends` / `:model_validation_providers`. `Artifact.Catalog`
(orbital_artifact) is the runtime aggregate over every loaded application: `fetch/1`,
`contracts/0`, `validate/2`, `infer/2`. `contract("x.v1")` fields resolve through it when an artifact
is validated, so a spec never names a catalogue and never depends on a higher package. A name
declared twice raises. Catalogues today: `OrbitData.ArtifactCatalog`, `Optimizer.ArtifactCatalog`,
`Planning.ArtifactCatalog`, and `Contracts.CentralCatalog` (orbital_dynamics: everything not yet moved
beside its producer; C5 empties it). `Contracts.RegistryCatalog` is the aggregate facade used by schema
export, lint and capabilities.

### Vocabularies, model limits, assumptions: referenced, never copied

A vocabulary is a literal list or a lazy source `{Mod, :fun, args}` / `{Mod, :fun, args, key}`
(`key` is taken out of the returned map; atoms become strings). It is evaluated when the
validator or schema runs, never at compile time, so specs never create a compile
dependency on the producer. Declare the vocabulary once on the producer
(`capabilities/0`) and reference it. `model_limits(source)` and `assumptions(source)` declare
the optional field whose value must equal the producer's declared value
(`const: {:source, source}` underneath).

### Generated functions

`__spec__/0` (the data), `contracts/0` + `validate_contract/3` (the `Artifact.Contract`
behaviour; `contracts/0` returns the legacy registry map plus `"spec_module"`), `validate/2`
(`{:ok | :error, report}` through `Artifact.Contract.validate/3`), `issues/2` (raw issue list at a
path), `json_schema/0` (inline schema), `json_document/1` (the exported document; options in
`Spec.JsonSchema.document/2`). `Spec.Group` publishes several specs as one contract module
(used where a producer validates an artifact and its row contracts through one module).

### Semantic checks

`semantic_checks(artifact, path) :: [issue]`, defined on the spec module. It runs **only
when the derived primitive checks found nothing**, so it may assume the declared types and
required fields. Build issues with `issue(path, message)`. Nested specs run their own
`semantic_checks` with the nested path. Do not repeat type, required, enum or range checks.

**Nested failures.** Issues found inside a `nested/1` or `contract/1` value count as nested
issues; by default they suppress the parent's `semantic_checks/2` as well (the parent may assume
fully valid data). A spec declared with `semantic_checks: :after_own_primitives` runs its
`semantic_checks/2` unless its OWN fields (types, required, enums, ranges of its declared
fields, including `contract/nested` fields not being objects) failed. Use it when the parent's
replay/handoff checks must keep reporting next to a failing embedded artifact (the reason
`contract("x.v1")` could not replace embedded old-validator calls before C6u). Such checks read nested values
defensively (they can be invalid). Implementation: `Spec.Validator` tags nested issues
internally and strips the tag before returning; default mode is unchanged, so no existing
outcome moves (`orbital_artifact/test/.../spec/semantic_mode_test.exs`).

### Error format

Same issue maps as today's contracts: `%{"severity" => "error", "path" => "$.a.b[2]", "message" => m}`.
Messages follow the dominant hand-written ones: `is required`, `must be a string`, `must be a non-empty string` (pattern `\S` or `min: 1`),
`must be a number`, `must be an integer` / `must be a non-negative integer` (integer with `min: 0`),
`must be non-negative` (number, `min: 0`), `must be between 0.0 and 1.0`, `must be at least N`,
`must be a map`, `must be an object` (list rows), `must be a list`, `must be a proper list`,
`must be one of [...]`, `must equal <const>`, `must be a three-element number array`,
`must be a stable ID string`, `must match stable ID pattern ...`. Order: declaration order (the
old validators prepended, so produced the reverse). One type error per field; no duplicate
`must be a map` + `must be an object` pairs.

### JSON Schema export

`Spec.JsonSchema.document/2` reproduces the layout of `schemas/<name>.schema.json`: wrapper
(`$schema`, `$id`, `title`, `x-orbital-dynamics`), inline schema, `$defs` for each directly
nested contract. A nested contract that is spec-backed contributes its derived schema; one that
is not yet converted comes from the legacy builder through `def_fun` (wired in
`Schema.JsonDocument`), so a converted artifact can nest unconverted ones and vice versa.
`Schema.JsonDocument.build/3` dispatches on `"spec_module"` in the registry entry.

## Equivalence harness (`Spec.Equivalence`)

Run it for every converted artifact (template: `packages/orbital_dynamics/test/orbital_dynamics/artifact_spec/pilot_equivalence_test.exs`).

1. **Schema**: `schema_diff(expected_file_json, derived_json)` must be `[]`, or every difference is
   deliberate: recorded in `refactor/DECISIONS.md`, the schema file regenerated, an
   `oracle_expected.md` entry written.
2. **Validator**: `corpus(spec, base_artifacts)` builds the corpus: every base artifact (`base:N`,
   from `find_artifacts("study_results", matcher)`, an evenly spaced sample of at most 5) plus mutations:
   `drop:<path>` (each required field), `type:<path>` (wrong type; for lists also a wrong item),
   `enum:`, `pattern:`, `range:`, recursing into nested objects and the first list element.
   `outcomes(corpus, validate_fun)` -> `%{label => %{"accept", "issues"}}`. `compare(old, new, allow:)`
   returns `%{total, agree, differences, unexpected}`.
3. **The old validator may be deleted.** Record its outcomes once with
   `refactor/scripts/C2/record_snapshot.exs` (it restores the old contract module from git,
   renames it, writes `test/fixtures/equivalence/<contract>.json`) and compare the spec against
   the snapshot from then on.

Difference kinds: `:new_stricter` (old accepted, new rejects; also: both reject but new flags the
mutated path or a child of it); `:new_looser` (a bug in the spec, never allowed);
`:path_mismatch` (new reports a path the old did not); informational, never failures:
`:message_mismatch`, `:cascade_dropped` (old kept checking dependents after a type error),
`:old_crashed` (old validator crashed, new names the real path), `:path_refined` (`$.ids` ->
`$.ids[0]`). `:missing_in_new` means the corpus labels changed (the spec changed since the
snapshot): re-record. Pilot rule: `new_stricter` is allowed for mutations (`allow: [{:new_stricter,
~r/^(?!base:)/}]`) because the spec enforces what the exported schema already advertised, but
every `base:` (a real artifact) must stay accepted.

## Converting one artifact: recipe

1. **Find all pieces.** For contract `X.v1`:
   - registry entry: `grep -rn '"X.v1"' packages/*/lib/**/contracts/*registry*` (field lists);
   - checks: the `validate_contract("X.v1", ...)` clause and the modules it calls;
   - schema: `json_schema_property_router.ex` clause for `"X.v1"`, the property
     dispatch/router modules it names, `*_json_schema.ex`, `*_schema_providers.ex`, entries
     in `Schema.FieldTypeHints` used only by X, and the capability context
     (`*_capability_context.ex`) for vocabularies;
   - vocabularies/limits: producer `capabilities/0`;
   - tests and fixtures: `grep -rl X packages/*/test packages/orbital_dynamics/study_results`.
   Write the list in your node report; for each piece decide *delete / move / keep (shared)*.
2. **Generate the spec** (skip for tiny artifacts, hand-write those):

       cd packages/orbital_dynamics
       mix run ../../refactor/scripts/C2/dump_contract.exs X.v1 > /tmp/X.contract.json
       python3 -I ../../refactor/scripts/C2/schema_to_spec.py --contract /tmp/X.contract.json \
         --schema schemas/X.schema.json --module Orbital.Foo.XSpec --out lib/.../x_spec
       mix format

   The script reads the *current exported schema* (types, enums, bounds, nested shapes) and the
   registry entry (field order, nested contracts) and emits the root module plus fragment
   modules for large or repeated nested objects. By construction the derived schema equals the
   old one (anything it cannot express is carried in `schema:`). It knows nothing about the
   validator: that is what steps 3-6 add. Add `import_deps: [:orbital_artifact]` to the package's
   `.formatter.exs` for the DSL's no-parentheses formatting.
3. **Replace literals by references.** Every `enum([...])` / `keys: [...]` / `const: [...]` /
   `model_limits` copy of a producer list becomes a vocabulary source (grep the generated files).
   Fields that the old schema typed `:json_term` through `schema:` can usually be given a real type.
   Duplicated fragments across specs (policy_decision, activity_context, ...) belong in one
   shared fragment module owned by the lowest package that uses them.
4. **Move the semantic checks.** Open the old validator and split it. Delete every line a derived
   check now covers (`require_fields`, `expect_type`, `validate_stable_ids`, enum/range checks,
   `validate_rows` for nested specs). Move what is left into `semantic_checks/2`, rewriting
   `[error | issues]` accumulation as returning a list (`issue/2`). Nested contract references the old
   code validated by calling another validator become `contract("name.v1")` fields (and the call
   disappears). If the validator is too entangled to split in this node, use the bridge (below)
   and say so in the report.
5. **Register.** Put the spec module in its package's catalogue (`<Pkg>.ArtifactCatalog.contract_modules/0`;
   create the catalogue and the `artifact_catalogs` env entry in `mix.exs` if the package has none; until the spec
   leaves orbital_dynamics, `Contracts.CentralCatalog`) in place
   of the old contract module (or `use Spec.Group` when several contracts shared one module); keep
   any `generated_id_scopes/0`-style functions on a small wrapper module. Remove the old registry
   entry so `contracts/0` has no duplicate.
6. **Run the harness** (record the old snapshot *before* step 5 deletes the old module; see
   `record_snapshot.exs` header). Fix the spec until `unexpected == []`. Each remaining
   `new_stricter` class must be explainable ("the old validator never checked X, the schema
   advertises it"); log material ones in DECISIONS. A `:new_looser` or `:path_mismatch` is a spec bug
   or a lost check: fix it.
7. **Regenerate schemas:** `cd packages/orbital_dynamics && mix orbital_dynamics.schema.export --all
   --directory schemas --output schemas/orbital_dynamics.schema_bundle.v1.json`. Review `git
   diff --stat schemas`: only the artifacts you declared deliberate may change (also the
   `$defs` of parents that nest yours). Add `oracle_expected.md` entries; run `tools/oracle check`.
8. **Delete old pieces, but only when unshared:** for each module/function/hints entry of step 1,
   `grep` for remaining callers (other contracts often share row schemas, property dispatchers
   and providers); delete when none, otherwise keep and note "shared with Y" in the report. Remove
   dead router clauses and provider map entries; the compiler (`--warnings-as-errors`, unused
   attributes) finds the rest.
9. **Move tests** to the producer package and validate with `import Orbital.Artifact.TestHelpers`
   (`assert_valid_artifact/2`, `valid_artifact?/2`, `validate_artifact/2`; in orbital_artifact's lib, so every package can use it;
   fixtures come from `test/fixtures` of that package, see `orbital_orbit_data/test/.../accepted_state_contract_test.exs`).
   Moving the **old** tests that exercised the old contract to the spec module's package, keep assertions on
   issue paths and messages (adjust to the table in "Error format" only where the old message
   was inconsistent, and log it). Add the equivalence test and fixture snapshot.
10. Gate: `tools/gate <package>...`; targeted tests for every file touched; oracle if shapes moved.

### Bridging (when the old validator cannot be split yet)

`def semantic_checks(artifact, path), do: OldValidation.validate_report_artifact([], path, artifact)`.
Because semantic checks only run after the primitives pass, the old validator contributes only
what the spec does not derive. The registry, schema, and harness are already on the spec; only the
old validator body remains. Contracts 2 and 3 below use this. Finish by splitting the old
validator in a follow-up and removing the bridge (C6u: move the genuine checks into a
`<Spec>.Checks` module beside the spec, replace embedded calls to other validators by `contract(...)`
fields with `semantic_checks: :after_own_primitives`, delete the old module).

## Worked examples

1. **`accepted_planning_state.v1`** (+ `spacecraft_state_estimate.v1`, `maneuver_execution_delta.v1`),
   `packages/orbital_core/lib/orbital_dynamics/orbit_data/*_spec.ex`: the full recipe, no bridge.
   `AcceptedPlanningStateSpec` nests the two row specs (`nested/1`); row `schema_contract` is
   `required: :standalone`; the trust-boundary `anyOf` is `schema_keywords`, shared with the semantic
   check through `TrustBoundary`; `AcceptedStateContract` became a `Spec.Group` that keeps
   `generated_id_scopes/0`. Deleted: `AcceptedStateContractChecks`, `Schema.AcceptedStateJsonSchema`,
   router/dispatch clauses and execution-state providers, the special cases in `JsonDocument`.
   Snapshot script: `refactor/scripts/C2/record_accepted_state_snapshot.exs`.
2. **`contact_allocation_report.v1`**, `packages/orbital_dynamics/lib/orbital_dynamics/contracts/contact_allocation_report_spec/`:
   generated, then hand edits (`edit_pilot_specs.py`): vocabularies from
   `ContactAllocation.capabilities/0`, `model_limits` from the capability context with
   `const_message`, bridge for the 1800-line validator. Derived schema equals the old one exactly. The row schemas
   and `ContactAllocationValidation` are shared with the five summary contracts, so they stay.
3. **`campaign_plan.v1`**, `.../contracts/campaign_plan_spec/`: generated, bridge to
   `CampaignArtifactValidation.validate_plan/2`; nests 25 legacy contracts (`$defs` come from the
   legacy builder through `def_fun`). The harness found a real schema bug, see Pitfalls.

## Pitfalls

- **The old schema can be wrong, and the spec shows it.** `timeline_activity_precondition_summaries`
  was exported as `"type": "object"` (a `FieldTypeHints` default) while the artifact holds a list;
  the real artifact failed the first derived validator. Fix the spec, regenerate, log it (BUG/DEC).
- **Hints are global by field name.** `Schema.FieldTypeHints` types a field the same way in every
  artifact. After converting, drop an entry only when no unconverted artifact uses that field name.
- **Optional means null-tolerant.** Old optional checks accepted `nil`/`:null`. A required field
  holding `null` fails unless `nullable: true`. Exported `"type": [t, "null"]` appears only with an
  explicit `nullable: true`.
- **`required: :standalone`** is for the identifier fields of a row contract embedded in a parent
  that does not carry them. Do not use it for fields the parent also requires.
- **Cascades.** The old validators kept checking dependents after a type error (and crashed on
  some shapes: `old_crashed`). The spec skips `semantic_checks` once primitives fail, so the new
  report is a subset. Do not re-add the cascade.
- **Messages are not uniform in the old code** (`must be a string` / `must be a binary`; the spec says `must be a string`,
  `must be an object` / `must be a map`). The harness reports them as informational
  `message_mismatch`; grep the tests for the old text before choosing to adjust a test.
- **Semantic checks that assumed bad shapes.** With derived primitives you can delete defensive
  `is_map`/`is_list` guards inside `semantic_checks`; nested specs only run their checks when valid.
- **Shared row schemas.** The converter emits per-root copies of fragments both pilots contain
  (`PolicyDecision`, `ActivityContext`, ...). Promote duplicates to one shared fragment per family;
  the generated `Provenance2`-style names are a sign.
- **Enum / `keys:` order is the schema order.** Keep vocabulary order stable or the schema file
  changes.
- **`const:` on a list** (model limits) replaces item checks: a wrong list fails as a whole with the
  const message (the old behaviour), while the schema still shows both `const` and the item `enum`.
- **Registry entry carries `"spec_module"`.** Code that iterates registry entries and exports them
  verbatim must drop it (`RegistryCapability` ignores it; `dump_contract.exs` removes it).
- **Wrapper-level conditions** (`allOf`/`anyOf` that `JsonDocument` adds from code for a handful of
  contracts: constraint report limits, environment capabilities, validation record registry
  conditions, planned/realized activity) are not derived. Convert them to `schema_keywords:`
  (static) or a `schema_keywords` function when you convert those contracts, and delete the branch
  in `JsonDocument`. The accepted-state and trust-boundary branches are already removed.
- **Sampling.** The corpus samples up to 5 base artifacts; raise `:max_artifacts` when the study
  results hold structurally different instances (e.g. with and without optional sections).
