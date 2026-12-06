defmodule OrbitalDynamics.LinkCapacitySummaryEmptyIdsTest do
  use ExUnit.Case, async: true

  alias Orbital.Contacts.ContactPlanning.LinkCapacity

  # BUG-INT-5: the summary omitted `contact_ids` / `selected_contact_ids` when they were empty,
  # but the contract (old registry and spec alike) requires both lists.
  test "summary of a report without selected contacts carries empty id lists and validates" do
    report = "study_results/link_capacity_report_v2.json" |> File.read!() |> :json.decode()

    assert report["rows"] != []
    assert Enum.all?(report["rows"], &(Map.get(&1, "selected_contact_ids", []) == []))

    summary = LinkCapacity.summary(report)

    assert summary["selected_contact_ids"] == []
    assert summary["selected_contact_count"] == 0
    assert is_list(summary["contact_ids"])

    assert {:ok, %{"schema_contract" => "link_capacity_summary.v2"}} =
             OrbitalDynamics.Schema.validate_artifact(summary)
  end

  test "summary of a report without rows carries empty id lists and validates" do
    report = "study_results/link_capacity_report_v2.json" |> File.read!() |> :json.decode()
    summary = LinkCapacity.summary(%{report | "rows" => []})

    assert summary["contact_ids"] == []
    assert summary["selected_contact_ids"] == []
    assert {:ok, _report} = OrbitalDynamics.Schema.validate_artifact(summary)
  end
end
