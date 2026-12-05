defmodule Orbital.Lineage.SummaryTest do
  use ExUnit.Case, async: true

  alias Orbital.Lineage.Summary

  defp declaration do
    %{
      prepare: &Map.put(&1, "prepared", true),
      header: %{
        contract: {:derived, "default.v1"},
        trust: %{
          row: ["trust_boundary", ["provenance", "trust_boundary"]],
          report: [["trust_boundary"], {:list, ["trust_boundaries"]}]
        },
        source_contracts: [{"x_contract", "x.v1"}]
      },
      steps: [
        {:fields, [{"n", :sum_count, & &1["n"]}, {"ids", :strings, & &1["ids"]}]},
        {:put, "report_count", &length/1},
        {:merge, &%{"double" => &1["n"] * 2}},
        {:acc, &Map.put(&1, "acc", true)}
      ]
    }
  end

  test "builds the header and runs the steps" do
    sources = [
      {"a",
       %{
         "n" => 1,
         "ids" => ["b"],
         "schema_contract" => "x.v1",
         "rows" => [%{"trust_boundary" => "t1"}]
       }},
      {"b",
       %{
         "n" => 2,
         "ids" => ["a"],
         "source_summary_schema_contract" => "x.v1",
         "trust_boundaries" => ["t0"]
       }}
    ]

    summary = Summary.build(sources, declaration())

    assert summary["paths"] == ["a", "b"]
    assert summary["count"] == 2
    assert summary["n"] == 3
    assert summary["ids"] == ["a", "b"]
    assert summary["double"] == 6
    assert summary["report_count"] == 2
    assert summary["acc"]
    assert summary["trust_boundaries"] == ["t0", "t1"]
    assert summary["trust_boundary_status"] == "declared"
    assert summary["contract"] == "x.v1"
    assert summary["x_contract"] == "x.v1"
    refute Map.has_key?(summary, "source_summary_model_counts")
  end

  test "no sources, no summary; no declared boundary is missing" do
    assert Summary.build([], declaration()) == nil

    summary = Summary.build([{"a", %{"n" => 0}}], declaration())
    assert summary["trust_boundary_status"] == "missing"
    refute Map.has_key?(summary, "contract")
  end

  test "report-level trust and no source counts" do
    declaration = %{
      header: %{contract: {:constant, "y.v1"}, trust: :report, counts: false},
      steps: []
    }

    sources = [
      {"a", %{"metadata" => %{"trust_boundary" => "m"}, "source_artifact_type" => "t"}},
      {"b", %{"rows" => [%{"trust_boundary" => "row"}], "trust_boundaries" => ["z"]}}
    ]

    summary = Summary.build(sources, declaration)
    assert summary["trust_boundaries"] == ["m", "z"]
    assert summary["contract"] == "y.v1"
    refute Map.has_key?(summary, "source_artifact_type_counts")
  end

  test "trust functions and routes" do
    declaration = %{
      header: %{
        contract: {:constant, "z.v1"},
        trust: {:report, [{:fun, &Map.get(&1, "row_trust")}]},
        counts: false
      },
      steps: [
        {:fields,
         [
           {"counts", :count_maps, &Map.get(&1, "counts")},
           {"ids", :string_lists, &Map.get(&1, "ids")}
         ]},
        {:routes, "routing", [{"count", "counts", nil}, {"ids", {:sorted, "ids"}, []}],
         directions: "directions"}
      ]
    }

    sources = [
      {"a", %{"row_trust" => "t", "counts" => %{"up" => 1}, "ids" => %{"down" => ["x"]}}},
      {"b", %{"trust_boundary" => "b", "counts" => %{"up" => 2}}}
    ]

    summary = Summary.build(sources, declaration)
    assert summary["trust_boundaries"] == ["b", "t"]
    assert summary["directions"] == ["down", "up"]

    assert summary["routing"] == %{
             "down" => %{"ids" => ["x"]},
             "up" => %{"count" => 3, "ids" => []}
           }

    assert Summary.build([{"a", %{}}], declaration)["routing"] == nil
  end

  test "subsets and parts" do
    declaration = %{
      header: %{contract: {:constant, "z.v1"}, trust: :report, counts: false},
      steps: [
        {:fields, [{"n", :sum_count, "n"}, {"tags", :strings, "tags"}]},
        {:subset, &(&1["kind"] == "summary"),
         [
           {:put, "summary_count", &length/1},
           {:fields, [{"n", :sum_count, "n"}, {"tags", :strings, "tags"}]}
         ], drop: :empty}
      ]
    }

    sources = [
      {"a", %{"kind" => "row", "n" => 1, "tags" => ["x"]}},
      {"b", %{"kind" => "summary", "n" => 0, "tags" => []}},
      {"c", %{"kind" => "summary", "n" => 5}}
    ]

    summary = Summary.build(sources, declaration)
    assert summary["summary_count"] == 2
    assert summary["n"] == 5
    assert summary["tags"] == ["x"]

    parts = %{
      parts: [
        {&(&1["kind"] == "row"), declaration},
        {&(&1["kind"] == "summary"), declaration}
      ],
      merge: %{
        header: false,
        steps: [{:fields, [{"count", :sum_count, "count"}, {"n", :sum_count, "n"}]}]
      }
    }

    assert Summary.build(sources, parts) == %{"count" => 3, "n" => 6}
    assert Summary.build([{"a", %{"kind" => "other"}}], parts) == nil
  end
end
