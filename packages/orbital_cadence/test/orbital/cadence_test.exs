defmodule Orbital.CadenceTest do
  use ExUnit.Case, async: true

  alias Orbital.Cadence
  alias Orbital.Cadence.OuterAdmission
  alias Orbital.Governance.AuthorityContext
  alias Orbital.Review.HandoffManifest

  defmodule WritingAdapter do
    @moduledoc false
    @behaviour Orbital.Cadence.Adapter

    @impl true
    def capabilities do
      %{
        "contract" => "cadence_consumer_dry_run_adapter.v1",
        "operations" => ["dry_run", "write"],
        "writes" => true
      }
    end

    @impl true
    def dry_run(_request, _opts), do: raise("must not be called")
  end

  defp manifest do
    context =
      AuthorityContext.new!(%{
        "schema_contract" => "authority_context.v1",
        "authority_source" => "mission-operations-authority-registry",
        "source_revision" => "cadence-smoke-1",
        "effective_from" => "2026-08-20T00:00:00Z",
        "valid_until" => "2026-08-21T00:00:00Z",
        "evaluation_time" => "2026-08-20T12:00:00Z"
      })

    {:ok, ^context, evaluation} = AuthorityContext.evaluate("explicit", context)
    source_id = "strategy:cadence-smoke"

    %{
      "schema_contract" => "scheduler_handoff_manifest.v2",
      "schema_version" => 2,
      "model" => "artifact_only_scheduler_handoff_manifest",
      "manifest_id" => "scheduler_handoff_manifest:#{source_id}",
      "source_artifact_type" => "campaign_strategy.v4",
      "source_artifact_id" => source_id,
      "eligibility_status" => "eligible",
      "authority_context" => context,
      "authority_context_evaluation" => evaluation,
      "row_count" => 0,
      "ready_count" => 0,
      "review_required_count" => 0,
      "blocked_count" => 0,
      "missing_import_count" => 0,
      "rows" => [],
      "provenance" => %{
        "source" => "CadenceSmokeTest",
        "source_artifact_type" => "campaign_strategy.v4",
        "source_artifact_id" => source_id
      },
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_scheduler_api_writes",
        "authorization_boundary" => "operator_review_or_scheduler_adapter_must_authorize_import",
        "row_source" => "empty_conformance_fixture",
        "deterministic_ordering" => "source_order"
      },
      "model_limits" => HandoffManifest.capability().known_limits |> Enum.map(&Atom.to_string/1)
    }
  end

  test "the capability declares a no-write, dry-run-only adapter contract" do
    capability = Cadence.capability()

    assert capability.writes == false
    assert capability.operations == ["dry_run"]
    assert capability.adapter_contract == "cadence_consumer_dry_run_adapter.v1"
    assert capability.outer_admission == OuterAdmission.limits()
    assert "scheduler_handoff_manifest.v2" in capability.supported_sources
  end

  defmodule EchoAdapter do
    @moduledoc false
    @behaviour Orbital.Cadence.Adapter

    @impl true
    def capabilities do
      %{
        "contract" => "cadence_consumer_dry_run_adapter.v1",
        "operations" => ["dry_run"],
        "writes" => false
      }
    end

    @impl true
    def dry_run(request, _opts) do
      {:ok,
       %{
         "status" => "conformant",
         "source_identity" => request["source_identity"],
         "authority_evidence" => request["authority_evidence"],
         "manifest_semantic_sha256" => request["manifest_semantic_sha256"],
         "idempotency_identity" => request["idempotency_identity"]
       }}
    end
  end

  test "the manifest contract is registered by orbital_review, below this package" do
    assert {:ok, Orbital.Review.HandoffManifest.ManifestSpec, _spec} =
             Orbital.Artifact.Catalog.fetch("scheduler_handoff_manifest.v2")

    assert {:ok, _report} =
             Orbital.Artifact.Catalog.validate(manifest(),
               contract: "scheduler_handoff_manifest.v2"
             )
  end

  test "dry-run validates a manifest through the catalogue and delegates to the adapter" do
    manifest = manifest()

    assert {:ok, result} = Cadence.dry_run(manifest, EchoAdapter)
    assert result["manifest_evidence"]["row_count"] == 0
    assert result["type"] == "cadence_consumer_conformance.v1"
    assert result["status"] == "conformant"
    assert result["source_identity"]["manifest_id"] == manifest["manifest_id"]
    assert result["conformance"]["writes_permitted"] == false
    assert byte_size(result["manifest_evidence"]["semantic_sha256"]) == 64
    assert result["idempotency"]["identity"] =~ "cadence_consumer_dry_run"

    assert {:ok, ^result} = Cadence.dry_run(manifest, EchoAdapter)
  end

  test "dry-run rejects an invalid manifest with a typed error before the adapter is called" do
    invalid = Map.put(manifest(), "row_count", -1)

    assert {:error, %{"type" => "cadence_consumer_conformance_error.v1", "code" => code}} =
             Cadence.dry_run(invalid, WritingAdapter)

    assert code =~ "invalid"
  end

  test "bounded dry-run requires exactly one positive timeout" do
    assert {:error, %{"code" => "invalid_timeout_options"}} =
             Cadence.bounded_dry_run(manifest(), WritingAdapter, [], [])

    assert {:error, %{"code" => "invalid_timeout_options"}} =
             Cadence.bounded_dry_run(manifest(), WritingAdapter, [], timeout: 0)

    assert {:error, %{"code" => "invalid_timeout_options"}} =
             Cadence.bounded_dry_run(manifest(), WritingAdapter, [], timeout: 5, other: 1)
  end

  test "outer admission rejects non-map and struct input and bounds top-level fields" do
    limits = OuterAdmission.limits()

    assert OuterAdmission.validate(manifest()) == :ok
    assert {:error, %{"code" => "invalid_outer_input"}} = OuterAdmission.validate([1, 2])
    assert {:error, %{"code" => "invalid_outer_input"}} = OuterAdmission.validate(%URI{})

    too_wide = Map.new(1..(limits["max_top_level_fields"] + 1), &{"field_#{&1}", 1})
    assert {:error, %{"code" => "unsafe_outer_input"}} = OuterAdmission.validate(too_wide)

    assert {:error, %{"code" => "unsafe_outer_input"}} =
             OuterAdmission.validate(%{"a" => 1, a: 2})

    assert {:error, %{"code" => "invalid_outer_input"}} = Cadence.dry_run(:nope, WritingAdapter)
  end
end
