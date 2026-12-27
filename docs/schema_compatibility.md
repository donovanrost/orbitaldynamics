# Published JSON Schemas

Copy the [schema directory](../packages/orbital_fixtures/schemas/) to use it offline.
Open [manifest.json](../packages/orbital_fixtures/schemas/manifest.json) and check
`schema_contract` for the bundle format (`orbital_dynamics.schema_bundle.v1`).
Look up the exact contract name in `schemas`. For `instance_schema_contract`, read
the instance's `schema_contract`. For `explicit`, select the contract from the
exchange context. An instance need not carry a separate `schema_version`.

Verify the SHA-256 of the file bytes including the final LF against the pinned
manifest. Load that file in a Draft 2020-12 validator. All references are local.
The `$id` identifies the contract and should never be fetched. For example,
use [scheduler handoff](../packages/orbital_fixtures/schemas/scheduler_handoff_manifest.v2.schema.json)
for plans and [timeline feedback](../packages/orbital_fixtures/schemas/timeline_feedback_report.v2.schema.json)
for reconciliation. Structural validation leaves semantic checks to the runtime,
including checks on schema-sourced review and feedback rows. Treat `format` as an annotation.

## Version rules

- A breaking change needs a new contract name, file and `$id`. Increment the contract
  version in the owning spec, update any instance version constants and register
  the new name. Breaking changes include removing or renaming a field, requiring
  another field, narrowing a type, enum, bound or pattern, changing a constant or
  field meaning, and closing an open object.
- Adding an optional field, widening a constraint or editing annotations is
  compatible. Increment the spec's `revision:` (default 1) whenever published
  bytes change under the same name, including changes to embedded definitions.
  For the stand-alone study and dataset schemas the revision lives in
  `OrbitalDynamics.Schema.Distribution`. The gate compares digests and revisions
  with the merge base. Reviewers classify compatibility.
- Each bundle tracks the current registry. Keep a contract while the library
  emits or accepts it. Retrieve older bundles from the corresponding Git revision.

### Relay summary revision 2

The pre-release `relay_data_path_summary.v1` contract was replaced in place.
Revision 2 requires assigned-service evidence on relay rows and changes the
model and assumptions. Treat this as a breaking change. Use the original
revision 1 bundle to read older artifacts. To produce current evidence, rerun
the declared chain with a contact plan, release time and bit count.

## Pattern dialect

[JSON Schema patterns](https://json-schema.org/draft/2020-12/json-schema-validation#section-6.3.3)
use ECMA-262 without multiline mode and stay within the [RE2 subset](https://github.com/google/re2/wiki/Syntax).
Both treat `$` as the absolute end. [Python re](https://docs.python.org/3/library/re.html)
also matches before a final LF. For strict tokens, use an RE2-backed pattern
keyword as in the [offline check](../tools/schema_conformance/check.py).
The runtime uses PCRE's `dollar_endonly` option.

## Regeneration

From `packages/orbital_dynamics`, run `mix orbital_dynamics.schema.publish`.
Use `--check` for a byte comparison without writes. The command selects the test
environment to include the evidence catalogue. Remove retired files when retiring
a contract. The [conformance instructions](../tools/schema_conformance/README.md)
cover provisioning and offline verification.

## Execution and tracking inputs

`realized_activity.v2` closes the input object and uses canonical field names.
Snapshots and studies embedding it move to `realized_state_snapshot.v3` and
`study_manifest.v3`. These replace the previous input versions. Report slots
that preserve raw evidence accept objects so reviewers can inspect rejected
input. Historical source labels on reports do not select an input parser.
The optional plan pin widens `scheduler_handoff_manifest.v2`.

`tracking_input.v1` describes a single embedded or locally resolved TDM.
Schema validation checks the declarations. Ingestion additionally verifies
the digest, participant mapping, time scale and observable-dependent scaling.
Execution ingestion checks time ordering, handoff identity and plan revision.
