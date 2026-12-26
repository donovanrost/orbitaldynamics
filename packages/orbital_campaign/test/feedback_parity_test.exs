defmodule Orbital.Campaign.FeedbackParityTest do
  use ExUnit.Case, async: true

  alias Orbital.Activity.Timeline.Normalize
  alias Orbital.Campaign.{FeedbackCorpus, FeedbackInput}
  alias Orbital.Timeline.Feedback
  alias Orbital.Timeline.Transitions.RevisionReplay

  @tag :golden
  test "mixed inputs preserve canonical normalized rows, list reports and delivery order" do
    plan = FeedbackCorpus.evidence_plan()
    normalized = Normalize.normalize_activities(plan)

    assert FeedbackCorpus.digest(normalized) ==
             "c09b906c59e05d4f1c76d0df56d17ef77b41932e6123c2329e27d56e0a72a75d"

    revision = RevisionReplay.normalized_revision_id(normalized)
    manifest = FeedbackCorpus.manifest(plan, revision)
    rows = FeedbackCorpus.evidence_delivery(revision)
    report = Feedback.reconciliation(plan, rows)

    assert FeedbackCorpus.report(report) ==
             "d1140a5ddaca1d38fff23ebc9890e6da842fa21b7137cfeebe3b92237d9939cf"

    {review_plan, review_rows} = FeedbackCorpus.review_inputs(plan, rows)

    assert FeedbackCorpus.report(
             Feedback.reconciliation(review_plan, FeedbackCorpus.malformed(review_rows))
           ) ==
             "9b7f7bc854e74194f1f4da09aefeea37f01a1a4c36441eba667e577418084890"

    reopen = fn -> Stream.map(rows, &(JSON.encode!(&1) <> "\n")) end

    assert {:ok, summary, hash} =
             FeedbackInput.reduce(
               plan,
               manifest,
               reopen,
               FeedbackCorpus.start(),
               &FeedbackCorpus.add/2
             )

    assert summary == Map.delete(report, "rows")

    assert FeedbackCorpus.finish(FeedbackCorpus.add(summary, hash)) ==
             "2a22ff3b772edda675b7ce8915708f8a85372c256e2c76c7a776fd85f6f82a3b"
  end

  test "metadata aliases, false and zero survive projection with integrity and timing checks" do
    plan = [
      %{
        id: "a",
        type: "observe",
        starts_at_s: 0,
        start_s: 1,
        ends_at_s: 4,
        dependency_activity_ids: ["missing"],
        metadata: %{target_priority: 0, payload_available: false, cloud_fraction: 0.5},
        cloud_cover_fraction: 0.0
      }
    ]

    realized = [
      %{
        id: "r",
        planned_activity_id: "a",
        status: "completed",
        actual_starts_at_s: 2,
        payload_available: false,
        product_ids: []
      }
    ]

    [row] =
      Feedback.reconciliation(plan, realized,
        validate_missing_dependencies?: true,
        timing_variance_threshold_s: 1
      )["rows"]

    assert row["planned_starts_at_s"] == 0
    assert row["start_delta_s"] == 2
    assert row["timing_variance_status"] == "exceeds_threshold"
    assert row["missing_dependency_activity_ids"] == ["missing"]
    assert row["source_activity_context"]["target_priority"] == 0
    assert row["realized_activity"]["payload_available"] == false
    assert row["realized_activity"]["product_ids"] == []
    assert row["source_activity_context"]["cloud_cover_fraction"] == 0.0
  end

  test "lifecycle evidence preserves empty timeline ids and atom names in the review source" do
    activity = %{"id" => "a", "type" => "observe", "starts_at_s" => 1, "ends_at_s" => 4}
    feedback = [%{"id" => "r", "planned_activity_id" => "a", "status" => "completed"}]

    for {input, expected} <- [{"", ""}, {:null, "null"}] do
      [row] = Feedback.reconciliation([Map.put(activity, "timeline_id", input)], feedback)["rows"]
      assert row["source_protection_decision"]["timeline_id"] == expected
    end

    plan = [Map.put(activity, "metadata", %{status: :null})]
    [row] = Feedback.reconciliation(plan, feedback)["rows"]
    assert row["status_transition"]["from"] == "null"
    assert row["planned_protection_decision"] == "review_change"
    assert row["planned_protection_reason"] == "unsupported_activity_status"
  end

  test "provenance retains zero-weight and excluded observations without changing the rate" do
    plan =
      for id <- ~w(a b c) do
        %{
          "id" => id,
          "type" => "observe",
          "target_id" => "target",
          "starts_at_s" => 0,
          "ends_at_s" => 1
        }
      end

    realized =
      for id <- ~w(a b c) do
        %{
          "id" => id,
          "trust_boundary" => id,
          "status" => if(id == "a", do: "completed", else: "failed"),
          "feedback_weight" => if(id == "b", do: 0, else: 1),
          "target_id" => if(id == "c", do: "other", else: "target")
        }
      end

    report = Feedback.reconciliation(plan, realized)
    assert report["operational_feedback"]["observation_success_rate"] == %{"target" => 1.0}
    [source] = report["operational_feedback_provenance"]["sources"]

    assert source["feedback_trust_boundaries"] == %{
             "observation_success_rate" => %{"target" => ~w(a b c)}
           }
  end

  test "malformed realized metadata is reported regardless of optional lifecycle fields" do
    for metadata <- ["note", [], false, 0],
        extras <- [%{}, %{"locked" => true, "executed" => true, "spacecraft_id" => "sc1"}] do
      input = Map.merge(extras, %{"id" => "r1", "status" => "completed", "metadata" => metadata})
      [row] = Feedback.reconciliation([], [input])["rows"]
      assert row["realized_activity"] == input
      assert row["realized_status"] == "invalid"
      assert row["invalid_realized_feedback_input_reason"] == "invalid_realized_feedback_metadata"

      assert row["activity_id"] ==
               "invalid_realized_feedback:invalid_realized_feedback_metadata:1"
    end
  end

  test "equal realized ids retain last-delivery precedence for typed planned activities" do
    typed =
      Orbital.Activity.from_map!(%{
        "id" => "typed",
        "type" => "observe",
        "starts_at_s" => 1,
        "ends_at_s" => 2,
        "target_id" => "p"
      })

    realized = [
      %{id: "r", planned_activity_id: "typed", status: "completed", reason: "first"},
      %{id: "r", planned_activity_id: "typed", status: "failed", reason: "last"}
    ]

    [row] = Feedback.reconciliation([typed], realized)["rows"]
    assert row["realized_status"] == "failed"
    assert row["reason"] == "last"
    assert row["source_protection_decision"]["approved"] == false
    assert row["status_transition"]["from"] == "planned"
    assert row["status_transition"]["to"] == "failed"
  end

  test "invalid planned rows retain review evidence without a protection decision" do
    [row] =
      Feedback.reconciliation([%{"id" => "bad", "type" => "observe", "metadata" => 2}], [])[
        "rows"
      ]

    assert row["invalid_activity_input"] == true
    assert row["invalid_activity_input_reason"] == "invalid_activity_shape"
    assert row["status_transition"]["transition_type"] == "removed"
    refute Map.has_key?(row, "source_protection_decision")
  end
end
