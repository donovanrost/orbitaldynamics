defmodule Orbital.Campaign.FeedbackInputTest do
  use ExUnit.Case, async: true

  alias Orbital.Campaign.FeedbackInput
  alias Orbital.Review.HandoffManifest
  alias Orbital.Timeline.Feedback

  setup do
    plan =
      for id <- ~w(a b c),
          do: %{
            "id" => id,
            "type" => "observe",
            "starts_at_s" => 1,
            "ends_at_s" => 4,
            "timeline_id" => if(id == "a", do: "single", else: "shared")
          }

    template =
      HandoffManifest.from_planned_activity(
        Map.put(hd(plan), "schema_contract", "planned_activity.v2")
      )

    rows =
      for {{id, activity}, rank} <- Enum.with_index([{"h", "a"}, {"old", "unknown"}], 1) do
        %{
          "id" => id,
          "activity_id" => activity,
          "rank" => rank,
          "import_action" => "review_operational_timeline",
          "import_status" => "not_applicable"
        }
      end

    manifest =
      template
      |> Map.reject(fn {k, _} -> String.ends_with?(k, "_counts") end)
      |> Map.merge(%{"manifest_id" => "m", "row_count" => 2, "rows" => rows})
      |> HandoffManifest.pin_plan(plan)

    bound = %{
      "schema_contract" => "realized_activity.v2",
      "id" => "run",
      "manifest_id" => "m",
      "handoff_row_id" => "h",
      "planned_activity_id" => "a",
      "plan_revision" => manifest["plan_revision"],
      "status" => "completed",
      "actual_starts_at_s" => 2,
      "actual_ends_at_s" => 5
    }

    %{plan: plan, manifest: manifest, bound: bound}
  end

  defp deliver(ctx, rows) when is_list(rows) do
    data = Enum.map_join(rows, "\r\n", &JSON.encode!/1)
    deliver(ctx, fn -> for <<byte <- data>>, do: <<byte>> end)
  end

  defp deliver(ctx, reopen),
    do: FeedbackInput.reduce(ctx.plan, ctx.manifest, reopen, [], &[&1 | &2])

  test "malformed wrappers retain the catalogue's first located error before delivery", ctx do
    for manifest <- [
          nil,
          [],
          %{},
          %{"campaign_plan" => %{}},
          %{"candidate_refresh" => %{"rows" => :bad}},
          Map.put(ctx.manifest, "rows", [nil])
        ] do
      assert {:error, %{"errors" => [issue | _]}} =
               Orbital.Artifact.Catalog.validate(manifest,
                 contract: "scheduler_handoff_manifest.v2"
               )

      pointer = Orbital.Artifact.Spec.issue_pointer(issue, manifest)
      message = issue["message"]

      assert {:error,
              %{
                source: :manifest,
                reason: :invalid_manifest,
                pointer: ^pointer,
                message: ^message
              }} =
               deliver(%{ctx | manifest: manifest}, fn -> flunk("opened delivery") end)
    end
  end

  test "success and early rejection restore the caller's binary heap setting", ctx do
    floor = fn -> elem(Process.info(self(), :garbage_collection), 1)[:min_bin_vheap_size] end
    previous = floor.()
    assert {:ok, _, _} = deliver(ctx, [ctx.bound])
    assert floor.() == previous
    assert {:error, _} = deliver(ctx, [%{}])
    assert floor.() == previous
  end

  test "a published planned activity can be pinned and returned through its handoff", ctx do
    activity = %{
      "schema_contract" => "planned_activity.v2",
      "id" => "a",
      "type" => "command",
      "scenario_id" => "leo_1",
      "ground_station_id" => "site",
      "direction" => "command",
      "starts_at_s" => 1,
      "ends_at_s" => 4,
      "scheduler_handoff" => %{
        "external_id" => "command_1",
        "activity_type" => "command",
        "schema_contract" => "planned_activity.v2"
      }
    }

    manifest =
      activity |> HandoffManifest.from_planned_activity() |> HandoffManifest.pin_plan([activity])

    assert {:ok, _} = Orbital.Artifact.Catalog.validate(manifest)
    assert [handoff] = manifest["rows"]

    feedback = %{
      ctx.bound
      | "manifest_id" => manifest["manifest_id"],
        "handoff_row_id" => handoff["id"],
        "plan_revision" => manifest["plan_revision"]
    }

    assert {:ok, summary, [row]} =
             deliver(%{ctx | plan: [activity], manifest: manifest}, [feedback])

    assert row["activity_id"] == "a"
    assert Map.put(summary, "rows", [row]) == Feedback.reconciliation([activity], [feedback])
  end

  test "unperformed work omits timing, partial work needs a fraction and nested errors are located",
       ctx do
    missed = Map.put(ctx.bound, "status", "missed")
    assert {:error, %{pointer: "/actual_starts_at_s"}} = deliver(ctx, [missed])
    assert {:ok, _, _} = deliver(ctx, [Map.drop(missed, ~w(actual_starts_at_s actual_ends_at_s))])

    assert {:error,
            %{pointer: "", message: "completed_fraction is required for partial activity"}} =
             deliver(ctx, [Map.put(ctx.bound, "status", "partial")])

    assert {:error, %{pointer: "/deviations/0/kind"}} =
             deliver(ctx, [Map.put(ctx.bound, "deviations", [%{"kind" => "bad id"}])])

    assert {:error, %{pointer: ""}} = deliver(ctx, [Map.put(ctx.bound, "odd.key~/", 1)])

    deviation = %{"kind" => "late", "odd.key[1]~/" => 1}

    assert {:error, %{pointer: "/deviations/0"}} =
             deliver(ctx, [Map.put(ctx.bound, "deviations", [deviation])])
  end

  test "late duplicates, ambiguity and exact binding share list semantics", ctx do
    unknown = %{
      ctx.bound
      | "id" => "b",
        "handoff_row_id" => "old",
        "planned_activity_id" => "unknown"
    }

    ambiguous = %{
      "schema_contract" => "realized_activity.v2",
      "id" => "other",
      "timeline_id" => "shared",
      "status" => "missed"
    }

    rows = [ctx.bound, unknown, ambiguous, %{ctx.bound | "id" => "again"}]
    assert {:ok, summary, emitted} = deliver(ctx, rows)

    assert Map.put(summary, "rows", Enum.sort_by(emitted, & &1["activity_id"])) ==
             Feedback.reconciliation(ctx.plan, rows)

    assert summary["duplicate_realized_match_count"] == 1
    assert summary["ambiguous_timeline_match_count"] == 1
    assert Enum.map(Enum.reverse(emitted), & &1["activity_id"]) == ~w(unknown other a b c)
    assert List.last(emitted)["match_strategy"] == "unmatched_realized"

    raw = [nil | rows]
    source = fn _, _ -> Enum.map(raw, &{&1, nil}) end
    {summary, emitted} = Feedback.reduce(ctx.plan, source, [], &[&1 | &2], [])

    assert Map.put(summary, "rows", Enum.sort_by(emitted, & &1["activity_id"])) ==
             Feedback.reconciliation(ctx.plan, raw)
  end

  test "binding and contract failures identify the first offending line", ctx do
    for {field, value, reason} <- [
          {"manifest_id", "other", :manifest_mismatch},
          {"plan_revision", "timeline_revision.sha256:" <> String.duplicate("0", 64),
           :revision_mismatch},
          {"handoff_row_id", "other", :unknown_handoff_row},
          {"planned_activity_id", "b", :activity_mismatch},
          {"actual_ends_at_s", 0, :invalid_activity},
          {"status", "executed", :invalid_activity}
        ] do
      pointer = "/" <> field

      assert {:error, %{line: 2, pointer: ^pointer, reason: ^reason}} =
               deliver(ctx, [ctx.bound, Map.put(ctx.bound, field, value)])
    end

    assert {:error, %{line: 2, pointer: "", reason: :invalid_json}} =
             deliver(ctx, fn -> [JSON.encode!(ctx.bound), "\n{"] end)
  end

  test "invalid manifests and stale plans point to the manifest before opening the delivery",
       ctx do
    duplicate = put_in(ctx.manifest, ["rows", Access.at(1), "id"], "h")

    for {manifest, plan, pointer, reason} <- [
          {ctx.manifest, tl(ctx.plan), "/plan_revision", :stale_plan},
          {duplicate, ctx.plan, "/rows/1/id", :ambiguous_handoff_row},
          {Map.delete(ctx.manifest, "manifest_id"), ctx.plan, "/manifest_id", :invalid_manifest},
          {Map.put(ctx.manifest, "row_count", -1), ctx.plan, "/row_count", :invalid_manifest}
        ] do
      assert {:error, %{source: :manifest, pointer: ^pointer, reason: ^reason} = error} =
               deliver(%{ctx | plan: plan, manifest: manifest}, fn ->
                 flunk("unexpected delivery read")
               end)

      refute Map.has_key?(error, :line)
    end
  end

  test "manifest counts precede duplicate ids, stale plans and delivery errors", ctx do
    manifest =
      ctx.manifest |> put_in(["rows", Access.at(1), "id"], "h") |> Map.put("ready_count", 1)

    assert {:error, %{source: :manifest, pointer: "/ready_count", reason: :invalid_manifest}} =
             deliver(%{ctx | plan: tl(ctx.plan), manifest: manifest}, fn ->
               flunk("unexpected read")
             end)

    row = %{
      ctx.bound
      | "manifest_id" => "wrong",
        "status" => "executed",
        "handoff_row_id" => "unknown"
    }

    assert {:error, %{line: 1, pointer: "/status", reason: :invalid_activity}} =
             deliver(ctx, [row, %{}])

    assert {:error, %{line: 1, pointer: "/manifest_id", reason: :manifest_mismatch}} =
             deliver(ctx, [%{row | "status" => "completed"}, %{}])
  end

  test "changed, truncated and extended sources cannot return a partial result", ctx do
    row = JSON.encode!(ctx.bound)

    for second <- [[], [row <> " "], [row, "\n", row]] do
      key = make_ref()

      assert {:error, %{reason: :source_changed}} =
               deliver(ctx, fn -> if Process.put(key, true), do: second, else: [row] end)
    end
  end
end
