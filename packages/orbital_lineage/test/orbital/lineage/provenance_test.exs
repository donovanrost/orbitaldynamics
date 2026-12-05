defmodule Orbital.Lineage.ProvenanceTest do
  use ExUnit.Case, async: true

  alias Orbital.Lineage.Provenance

  defp replay do
    %{
      model: "replay",
      contract: "x.v1",
      assumptions: %{"a" => 1},
      steps: [
        {:copy, [{"rows", :integer}, {"counts", :map}]},
        {:fun, fn summary, _fields -> %{"double" => Map.get(summary, "row_count", 0) * 2} end}
      ],
      flags: [{"pressure", [{:positive, "rows"}, {:nonempty_map, "counts"}]}]
    }
  end

  test "the replay summary has a header, copied fields and flags" do
    summary = %{
      "count" => 2,
      "row_count" => 3,
      "rows" => 3,
      "paths" => ["p"],
      "trust_boundaries" => ["t"]
    }

    replay = Provenance.summary(replay(), summary, "src", "scope")

    assert replay["model"] == "replay"
    assert replay["source"] == "src"
    assert replay["contract"] == "x.v1"
    assert replay["source_report_count"] == 2
    assert replay["source_report_row_count"] == 3
    assert replay["source_report_paths"] == ["p"]
    assert replay["trust_boundaries"] == ["t"]
    assert replay["assumptions"] == %{"a" => 1, "replay_scope" => "scope"}
    assert replay["rows"] == 3
    assert replay["counts"] == %{}
    assert replay["double"] == 6
    assert replay["pressure"] == true
  end

  test "an empty summary has no contract" do
    assert Provenance.summary(replay(), %{}, "s", "c")["contract"] == nil
  end

  test "projection prefixes fields and replay flags, optionally in correlated groups" do
    summaries = %{"fam" => %{"n" => 2, "ids" => %{"k" => ["a"]}}}
    replay = %{"pressure" => true}

    assert Provenance.projection(
             %{
               prefix: "p_",
               flags: ["pressure"],
               fields: [{"n", :count}, {"ids", :merge_string_list_maps}]
             },
             summaries,
             "fam",
             replay
           ) == %{"p_pressure" => true, "p_n" => 2, "p_ids" => %{"k" => ["a"]}}

    groups = [
      %{
        steps: [{:project, [{"n", :count}]}, {:acc, &Map.put(&1, "extra", 1)}],
        select: ["extra"]
      },
      %{steps: [{:fun, fn family, _fields -> %{"seen" => family["n"]} end}]}
    ]

    assert Provenance.projection(
             %{prefix: "p_", flags: [], groups: groups},
             summaries,
             "fam",
             replay
           ) ==
             %{"p_extra" => 1, "p_seen" => 2}
  end

  test "contract_mode :any keeps any non-nil contract" do
    declaration = %{replay() | contract: "x.v1"} |> Map.put(:contract_mode, :any)

    assert Provenance.summary(declaration, %{"contract" => 5}, "s", "c")["contract"] == 5

    assert Provenance.summary(declaration, %{"contract" => nil, "n" => 1}, "s", "c")["contract"] ==
             "x.v1"

    assert Provenance.summary(replay(), %{"contract" => 5}, "s", "c")["contract"] == nil
  end

  test "identity projections and renamed flags" do
    summaries = %{
      "fam" => %{"contract" => "c.v1", "count" => 1, "row_count" => 2, "paths" => ["p"]}
    }

    assert Provenance.projection(
             %{prefix: "p_", identity: true, flags: [{"flag", "replay_flag"}], fields: []},
             summaries,
             "fam",
             %{"replay_flag" => false}
           ) ==
             %{
               "p_flag" => false,
               "p_contract" => "c.v1",
               "p_count" => 1,
               "p_row_count" => 2,
               "p_paths" => ["p"]
             }
  end
end
