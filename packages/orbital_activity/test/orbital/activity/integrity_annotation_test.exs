defmodule Orbital.Activity.IntegrityAnnotationTest do
  use ExUnit.Case, async: true

  test "overlapping rows can declare an exclusivity group in their context alone" do
    rows =
      for id <- ~w(a b) do
        %{
          "activity_id" => id,
          "timeline_id" => id,
          "starts_at_s" => 0,
          "ends_at_s" => 2,
          "activity_context" => %{"exclusivity_group" => "shared"}
        }
      end

    annotated = Orbital.Activity.Timeline.Normalize.annotate_timeline_integrity_rows(rows, false)

    for row <- annotated do
      assert row["timeline_integrity_issue_types"] == ["exclusivity_group_overlap"]
      assert row["exclusivity_violation_group"] == "shared"
    end
  end
end
