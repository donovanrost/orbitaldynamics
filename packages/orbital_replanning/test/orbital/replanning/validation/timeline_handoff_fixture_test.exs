defmodule Orbital.Replanning.Validation.TimelineHandoffFixtureTest do
  use ExUnit.Case, async: true

  alias Orbital.Evidence

  import Orbital.Replanning.Validation.TimelineHandoffFixtures,
    only: [
      timeline_diff_report_fixture_observations: 0,
      timeline_diff_report_fixture: 0,
      timeline_feedback_report_fixture_observations: 0,
      timeline_feedback_report_fixture: 0,
      scheduler_handoff_manifest_fixture_observations: 0,
      scheduler_handoff_manifest_fixture: 0
    ]

  test "verifies curated timeline diff report reference fixtures" do
    fixture_id = "fixture.artifact.timeline_diff_report.v2"

    assert {:ok, fixture} = Evidence.reference_fixture(fixture_id)

    assert fixture["model_id"] == "artifact.timeline_diff_report.v2"
    assert fixture["fixture_type"] == "curated_internal_artifact_regression"

    report = timeline_diff_report_fixture()

    assert {:ok, verification} =
             Evidence.verify_reference_fixture(
               fixture_id,
               timeline_diff_report_fixture_observations()
             )

    assert verification["status"] == "pass"
    assert Enum.all?(verification["checks"], &(&1["status"] == "pass"))

    stale_observations =
      timeline_diff_report_fixture_observations()
      |> Map.put("review_required_count", 3)

    assert {:ok, stale_verification} =
             Evidence.verify_reference_fixture(fixture_id, stale_observations)

    assert stale_verification["status"] == "fail"

    assert Enum.any?(
             stale_verification["checks"],
             &(&1["field"] == "review_required_count" and &1["status"] == "fail")
           )

    stale_row_derived_observations =
      timeline_diff_report_fixture_observations()
      |> put_in(["row_derived_diff_status_counts", "changed"], 1)

    assert {:ok, stale_row_derived_verification} =
             Evidence.verify_reference_fixture(fixture_id, stale_row_derived_observations)

    assert stale_row_derived_verification["status"] == "fail"

    assert Enum.any?(
             stale_row_derived_verification["checks"],
             &(&1["field"] == "row_derived_diff_status_counts" and &1["status"] == "fail")
           )

    assert {:ok, _valid_report} =
             Orbital.Artifact.Catalog.validate(report, schema_contract: "timeline_diff_report.v2")

    stale_row_count = Map.put(report, "row_count", 0)

    assert {:error, stale_row_count_report} =
             Orbital.Artifact.Catalog.validate(stale_row_count,
               schema_contract: "timeline_diff_report.v2"
             )

    assert Enum.any?(
             stale_row_count_report["errors"],
             &(&1["path"] == "$.row_count")
           )

    stale_added_count = Map.put(report, "added_count", 0)

    assert {:error, stale_added_count_report} =
             Orbital.Artifact.Catalog.validate(stale_added_count,
               schema_contract: "timeline_diff_report.v2"
             )

    assert Enum.any?(
             stale_added_count_report["errors"],
             &(&1["path"] == "$.added_count")
           )

    stale_model_limits = Map.put(report, "model_limits", ["artifact_level_only"])

    assert {:error, stale_model_limits_report} =
             Orbital.Artifact.Catalog.validate(stale_model_limits,
               schema_contract: "timeline_diff_report.v2"
             )

    assert Enum.any?(
             stale_model_limits_report["errors"],
             &(&1["path"] == "$.model_limits")
           )
  end

  test "verifies curated timeline feedback report reference fixtures" do
    fixture_id = "fixture.artifact.timeline_feedback_report.v2"

    assert {:ok, fixture} = Evidence.reference_fixture(fixture_id)

    assert fixture["model_id"] == "artifact.timeline_feedback_report.v2"
    assert fixture["fixture_type"] == "curated_internal_artifact_regression"

    report = timeline_feedback_report_fixture()

    assert {:ok, verification} =
             Evidence.verify_reference_fixture(
               fixture_id,
               timeline_feedback_report_fixture_observations()
             )

    assert verification["status"] == "pass"
    assert Enum.all?(verification["checks"], &(&1["status"] == "pass"))

    stale_observations =
      timeline_feedback_report_fixture_observations()
      |> Map.put("execution_uncertainty_missing_count", 0)

    assert {:ok, stale_verification} =
             Evidence.verify_reference_fixture(fixture_id, stale_observations)

    assert stale_verification["status"] == "fail"

    assert Enum.any?(
             stale_verification["checks"],
             &(&1["field"] == "execution_uncertainty_missing_count" and &1["status"] == "fail")
           )

    stale_row_derived_observations =
      timeline_feedback_report_fixture_observations()
      |> put_in(["row_derived_feedback_kind_counts", "maneuver"], 0)

    assert {:ok, stale_row_derived_verification} =
             Evidence.verify_reference_fixture(fixture_id, stale_row_derived_observations)

    assert stale_row_derived_verification["status"] == "fail"

    assert Enum.any?(
             stale_row_derived_verification["checks"],
             &(&1["field"] == "row_derived_feedback_kind_counts" and
                 &1["status"] == "fail")
           )

    assert {:ok, _valid_report} =
             Orbital.Artifact.Catalog.validate(report,
               schema_contract: "timeline_feedback_report.v2"
             )

    stale_row_count = Map.put(report, "row_count", 0)

    assert {:error, stale_row_count_report} =
             Orbital.Artifact.Catalog.validate(stale_row_count,
               schema_contract: "timeline_feedback_report.v2"
             )

    assert Enum.any?(
             stale_row_count_report["errors"],
             &(&1["path"] == "$.row_count")
           )

    stale_model_limits = Map.put(report, "model_limits", ["artifact_level_only"])

    assert {:error, stale_model_limits_report} =
             Orbital.Artifact.Catalog.validate(stale_model_limits,
               schema_contract: "timeline_feedback_report.v2"
             )

    assert Enum.any?(
             stale_model_limits_report["errors"],
             &(&1["path"] == "$.model_limits")
           )
  end

  test "verifies curated scheduler handoff manifest reference fixtures" do
    fixture_id = "fixture.artifact.scheduler_handoff_manifest.v2"

    assert {:ok, fixture} = Evidence.reference_fixture(fixture_id)

    assert fixture["model_id"] == "artifact.scheduler_handoff_manifest.v2"
    assert fixture["fixture_type"] == "curated_internal_artifact_regression"

    artifact = scheduler_handoff_manifest_fixture()

    assert {:ok, verification} =
             Evidence.verify_reference_fixture(
               fixture_id,
               scheduler_handoff_manifest_fixture_observations()
             )

    assert verification["status"] == "pass"
    assert Enum.all?(verification["checks"], &(&1["status"] == "pass"))

    stale_observations =
      scheduler_handoff_manifest_fixture_observations()
      |> Map.put("blocked_count", 0)

    assert {:ok, stale_verification} =
             Evidence.verify_reference_fixture(fixture_id, stale_observations)

    assert stale_verification["status"] == "fail"

    assert Enum.any?(
             stale_verification["checks"],
             &(&1["field"] == "blocked_count" and &1["status"] == "fail")
           )

    stale_row_derived_observations =
      scheduler_handoff_manifest_fixture_observations()
      |> put_in(["row_derived_import_status_counts", "blocked_missing_scheduler_handoff"], 0)

    assert {:ok, stale_row_derived_verification} =
             Evidence.verify_reference_fixture(fixture_id, stale_row_derived_observations)

    assert stale_row_derived_verification["status"] == "fail"

    assert Enum.any?(
             stale_row_derived_verification["checks"],
             &(&1["field"] == "row_derived_import_status_counts" and &1["status"] == "fail")
           )

    assert {:ok, _schema_report} =
             Orbital.Artifact.Catalog.validate(artifact,
               schema_contract: "scheduler_handoff_manifest.v2"
             )

    stale_row_count = Map.put(artifact, "row_count", 1)

    assert {:error, stale_row_count_report} =
             Orbital.Artifact.Catalog.validate(stale_row_count,
               schema_contract: "scheduler_handoff_manifest.v2"
             )

    assert Enum.any?(
             stale_row_count_report["errors"],
             &(&1["path"] == "$.row_count")
           )

    stale_ready_count = Map.put(artifact, "ready_count", 0)

    assert {:error, stale_ready_count_report} =
             Orbital.Artifact.Catalog.validate(stale_ready_count,
               schema_contract: "scheduler_handoff_manifest.v2"
             )

    assert Enum.any?(
             stale_ready_count_report["errors"],
             &(&1["path"] == "$.ready_count")
           )

    stale_import_action_counts = Map.put(artifact, "import_action_counts", %{})

    assert {:error, stale_import_action_counts_report} =
             Orbital.Artifact.Catalog.validate(stale_import_action_counts,
               schema_contract: "scheduler_handoff_manifest.v2"
             )

    assert Enum.any?(
             stale_import_action_counts_report["errors"],
             &(&1["path"] == "$.import_action_counts")
           )

    stale_import_status_counts =
      put_in(artifact, ["import_status_counts", "blocked_missing_scheduler_handoff"], 0)

    assert {:error, stale_import_status_counts_report} =
             Orbital.Artifact.Catalog.validate(stale_import_status_counts,
               schema_contract: "scheduler_handoff_manifest.v2"
             )

    assert Enum.any?(
             stale_import_status_counts_report["errors"],
             &(&1["path"] == "$.import_status_counts")
           )

    stale_model_limits =
      Map.put(artifact, "model_limits", Enum.drop(Map.fetch!(artifact, "model_limits"), 1))

    assert {:error, stale_model_limits_report} =
             Orbital.Artifact.Catalog.validate(stale_model_limits,
               schema_contract: "scheduler_handoff_manifest.v2"
             )

    assert Enum.any?(
             stale_model_limits_report["errors"],
             &(&1["path"] == "$.model_limits")
           )

    stale_execution_boundary =
      put_in(artifact, ["assumptions", "execution_boundary"], "cadence_api_write_ready")

    assert {:error, stale_execution_boundary_report} =
             Orbital.Artifact.Catalog.validate(stale_execution_boundary,
               schema_contract: "scheduler_handoff_manifest.v2"
             )

    assert Enum.any?(
             stale_execution_boundary_report["errors"],
             &(&1["path"] == "$.assumptions.execution_boundary")
           )

    stale_authorization_boundary =
      put_in(artifact, ["assumptions", "authorization_boundary"], "already_authorized")

    assert {:error, stale_authorization_boundary_report} =
             Orbital.Artifact.Catalog.validate(stale_authorization_boundary,
               schema_contract: "scheduler_handoff_manifest.v2"
             )

    assert Enum.any?(
             stale_authorization_boundary_report["errors"],
             &(&1["path"] == "$.assumptions.authorization_boundary")
           )
  end
end
