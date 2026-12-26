# orbital_artifact

Namespace `Orbital.Artifact`.

The domain-free artifact kernel. Declares an artifact once (`Spec`) and derives its validator and JSON Schema; owns the contract behaviour and engine, canonical encoding, declared identifiers, schema export policy, file lint, safe output and the catalogue resolver. It has no domain terms and no workspace dependencies.

## Main modules

- `Orbital.Artifact.Spec`, `Orbital.Artifact.Contract`, `Orbital.Artifact.ContractRegistry`
- `Orbital.Artifact.Catalog`: aggregates the package catalogues at runtime
- `Orbital.Artifact.Encoding`: the one canonical-JSON / stable-value helper set
- `Orbital.Artifact.Identifier`, `JsonExport`, `ExportPolicy`, `FileLint`, `SafeOutput`
- `Orbital.Artifact.TestHelpers`: validate artifacts in any package's tests

## Writing a spec

One module per artifact declares its fields, beside its producer. The validator, the JSON Schema and the `Artifact.Contract` registry entry are derived from that declaration; only cross-field and replay invariants stay hand-written.

```elixir
defmodule Orbital.Foo.Report do
  use Orbital.Artifact.Spec,
    contract: "foo_report.v1", family: "foo_report", version: 1,
    nested_contracts: ["bar_report.v1"]               # optional

  schema_contract_field()                             # const "foo_report.v1", required
  field :id, :stable_id, required: true
  field :status, enum({Producer, :capabilities, [], :statuses}), required: true
  field :bar, contract("bar_report.v1")               # validated by the registered contract
  field :rows, list_of(nested(Orbital.Foo.Row)), required: true
  field :window, :object, required: true do          # inline object
    field :starts_at_s, :number, required: true
    field :ends_at_s, :number, required: true
  end
  model_limits {Producer, :known_limits, []}          # must equal the producer's limits

  def semantic_checks(report, path) do                # optional, plain function
    if report["window"]["ends_at_s"] < report["window"]["starts_at_s"],
      do: [issue("#{path}.window", "ends_at_s must not precede starts_at_s")],
      else: []
  end
end
```

**Types** (`Spec.Types`): `:string`, `:stable_id`, `:integer`, `:number`, `:boolean`, `:map`, `:list`, `:json_term`, `enum(vocab)`, `list_of(t)`, `map_of(t, keys: vocab)`, `vector(n)`, `one_of([t])`, `nested(Mod)` (another spec or fragment, including its semantic checks), `contract("x.v1")` (resolved through `Artifact.Catalog` at validation time), and `:object` with a `do` block. Scalar constraints: `min:`, `max:`, `pattern:`, `const:`, `const_message:`, `closed:` (objects), `keys:` (maps).

**Field options**: `required: true | :standalone | false` (`:standalone` = required only when validated as the contract itself, not when embedded through `nested/1`; use it for identifier fields of a row contract embedded in a parent that does not carry them). `nullable: true` adds `null` to the exported type; optional fields always accept `nil`/`:null`, a required field only with `nullable: true`. `description:`, `schema: %{...}` (raw keywords merged into the exported schema, not enforced), `message:` (text of type/range issues on the field).

**`use` options**: `contract:`, `family:`, `version:`; `fragment: true` (a nested object, not a contract); `nested_contracts:` (names exported under `nested_contracts` and `$defs`; defaults to the `contract/1` and `nested/1` references); `closed: true`; `schema_keywords:` (keywords such as `allOf`/`anyOf` that cannot be derived); `semantic_checks: :after_own_primitives` (see below).

**Vocabularies, limits, assumptions are referenced, never copied.** A vocabulary is a literal list or a lazy source `{Mod, :fun, args}` / `{Mod, :fun, args, key}`, evaluated when the validator or schema runs, so a spec never has a compile dependency on its producer. Declare the vocabulary once on the producer (`capabilities/0`) and reference it. `model_limits(source)` and `assumptions(source)` declare the optional field whose value must equal the producer's declared value. Keep vocabulary order stable: it is the schema order.

**Semantic checks** run only when the derived primitive checks found nothing, so they may assume declared types and required fields; do not repeat type, required, enum or range checks. Issues found inside a `nested/1` or `contract/1` value suppress the parent's checks by default. `semantic_checks: :after_own_primitives` runs them unless the spec's own fields failed, for replay checks that must keep reporting next to a failing embedded artifact; such checks must read nested values defensively.

**Issue format**: `%{"severity" => "error", "path" => "$.a.b[2]", "message" => m}`, in declaration order, one type error per field. Messages: `is required`, `must be a string`, `must be a number`, `must be an integer`, `must be a non-negative integer`, `must be a map`, `must be an object` (list rows), `must be a list`, `must be one of [...]`, `must equal <const>`, `must be a stable ID string`.

**Generated functions**: `__spec__/0`, `contracts/0` and `validate_contract/3` (the `Artifact.Contract` behaviour), `validate/2`, `issues/2`, `json_schema/0`, `json_document/1`. `Spec.Group` publishes several specs as one contract module.

**Registering**: each package that owns artifacts has one catalogue module implementing `Orbital.Artifact.Catalog` (`contract_modules/0`) and lists it in its `mix.exs`:

```elixir
def application do
  [extra_applications: [:logger], env: [artifact_catalogs: [Orbital.OrbitData.ArtifactCatalog]]]
end
```

A name declared twice raises. In tests, `import Orbital.Artifact.TestHelpers` (`assert_valid_artifact/2`, `valid_artifact?/2`, `validate_artifact/2`).

**Pitfalls**
- `Schema.FieldTypeHints` types a field the same way in every artifact; drop a hint only when no other artifact uses that field name.
- A required field holding `null` fails unless `nullable: true`.
- `const:` on a list (model limits) replaces item checks: a wrong list fails as a whole with the const message.
- The registry entry carries `"spec_module"`; code that exports registry entries verbatim must drop it.
- Conditions the JSON document adds from code (`allOf`/`anyOf`) are not derived; express them as `schema_keywords:`.

## Workspace dependencies

None.

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Consumes `:artifact_catalogs`: modules implementing the catalogue behaviour; read from every loaded application by `Orbital.Artifact.Catalog`.

## Tests

```sh
tools/gate orbital_artifact
cd packages/orbital_artifact && mix test
```

## Reference dataset descriptors

`Orbital.Artifact.Dataset.from_map/1` validates a JSON descriptor with a kind,
lowercase SHA-256 digest, byte count, source and provenance object. A producer
version label is optional. `to_map/1` returns the wire representation and
`ref/1` returns the content reference, for example `iers.leap_seconds@sha256:<digest>`.
The digest covers the exact file bytes. For collections, `collection!/2` takes
metadata and named byte strings. It hashes a sorted GNU checksum manifest and
records the size and digest of each member.

### Sealed reference collections

The [descriptor schema](../orbital_fixtures/schemas/dataset.schema.json) allows an optional
member role. The [truth profile](../orbital_fixtures/schemas/truth_dataset.schema.json)
requires a revision, members with roles and structured provenance. Roles are `reference`,
`input`, `generator`, `lock`, `licence` and `documentation`. The generator lists tools,
entry members and external input digests. Its tool versions describe upstream releases.
The dataset version identifies a local revision. The licence object records attribution,
licence texts and the recorded redistribution status. An unclear status requires review
before redistributing the bundle.

`Orbital.Artifact.Dataset.Bundle.load!(directory, pin)` takes a pin of the form
`%{dataset: %{"ref" => "kind@sha256:…", "version" => "1"}, sha256: "…"}`.
The outer digest authenticates the exact reviewed `dataset.json` bytes relative to that pin.
The public reference identifies the sorted member names and bytes. Editing a role or licence
changes the descriptor digest. Editing a member also changes the content reference.

The loader verifies the entire inventory, including hidden files. It rejects links within
the collection, duplicate keys and case-insensitive name collisions. Limits are 1 MiB for
the descriptor, 32 MB per member and 64 MB total payload. Read the returned `members` map
to use the verified bytes. The loader never fetches upstream inputs. A generator can
check an external input with `Bundle.input_digest!/2`.

After regeneration, run `mix orbital.dataset.seal --check /absolute/bundle/path`.
This compares the files against the existing local descriptor and reports drift without
writing. Review every discrepancy. Seal only an intentional change, then update the
independent descriptor pin and affected references.

For a new collection, prepare `dataset.json` with kind, version, source, provenance and
a member list of name and role pairs. After reviewing the inputs and payload, run
`mix orbital.dataset.seal /absolute/bundle/path` from this package. The task refreshes
sizes and hashes only for explicitly listed members. Review the printed pin independently
and update the index and affected model records. Re-export the two standalone schemas
with `mix orbital.dataset.schemas ../orbital_fixtures/schemas`.

### String pattern portability

Use `Orbital.Artifact.Patterns` for digests, dataset tokens and UTC suffixes,
and `Orbital.Artifact.StableIdValidation.pattern/0` for stable identifiers.
For other complete tokens end the JSON Schema pattern with `(?![\s\S])`.
This assertion requires absolute end of input. A trailing dollar can match
before a final newline in PCRE and Python, even after a restricted character
class. The spec DSL rejects that spelling. Consumers need a regular expression
engine with negative lookahead support. RE2 cannot compile these patterns.
