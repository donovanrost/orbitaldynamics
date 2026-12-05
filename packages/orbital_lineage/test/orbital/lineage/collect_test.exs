defmodule Orbital.Lineage.CollectTest do
  use ExUnit.Case, async: true

  alias Orbital.Lineage.{Collect, Profile}

  @profile Profile.new(
             scopes: ["state"],
             artifact_keys: ["wrapped"],
             artifact_contract: "wrapper.v1",
             container_kinds: [
               {"package", &__MODULE__.package_row?/2},
               {"manifest", &__MODULE__.manifest_row?/2}
             ]
           )

  def package_row?(row, review), do: row["review_type"] == review.type

  def manifest_row?(row, review),
    do: row["source_review_type"] == review.type or row["import_action"] == review.action

  @declaration %{
    direct: ["report", "source_report"],
    artifact_fields: [:artifact, "report"],
    rules: [
      {:summary, %{count: "n", model: "summary_model", contract: "summary.v1"}},
      {:report,
       [
         {:rows, [nil, "report.v1"]},
         {:field_in, "source_summary_schema_contract", ["summary.v1"]}
       ]}
    ],
    review: %{
      type: "x_review",
      action: "review_x",
      rows_key: "source_x",
      embedded: ["source_x"],
      defaults: [{"subject", ["subject", "subject_id"]}],
      report: %{
        fields: %{"schema_contract" => "report.v1"},
        counts: [{"status_counts", "status"}]
      }
    }
  }

  test "direct keys are searched in each scope and then the container, lists expanded" do
    container = %{
      "state" => %{"report" => %{"rows" => [], "id" => "in_state"}},
      "report" => [%{"rows" => [], "id" => "a"}, %{"nope" => 1}, %{"rows" => [], "id" => "b"}]
    }

    assert [
             {"state.report", %{"id" => "in_state"}},
             {"report[0]", %{"id" => "a"}},
             {"report[2]", %{"id" => "b"}}
           ] = Collect.reports(@profile, container, @declaration)
  end

  test "reports inside wrapping artifacts inherit the trust boundary through the profile" do
    container = %{
      "wrapped" => %{
        "trust_boundary" => "wrap",
        "report" => %{"rows" => [], "id" => "inner", "provenance" => %{"note" => 1}}
      }
    }

    assert [{"wrapped.report", report}] = Collect.reports(@profile, container, @declaration)
    assert report["provenance"] == %{"note" => 1, "trust_boundary" => "wrap"}
  end

  test "summaries become reports naming their source summary" do
    container = %{
      "report" => %{"n" => 3, "model" => "summary_model", "schema_contract" => "summary.v1"}
    }

    assert [{"report", report}] = Collect.reports(@profile, container, @declaration)
    assert report["source_summary_schema_contract"] == "summary.v1"
    assert report["source_summary_model"] == "summary_model"
  end

  test "review rows of packages and manifests are rebuilt into a report" do
    container = %{
      "package" => %{
        "provenance" => %{"p" => 1},
        "rows" => [
          %{
            "review_type" => "x_review",
            "subject_id" => "s1",
            "status" => "Not-OK",
            "source_x" => %{"k" => 1}
          },
          %{"review_type" => "other"}
        ]
      },
      "source_manifest" => %{"rows" => [%{"import_action" => "review_x", "status" => "ok"}]}
    }

    assert [{"package.rows.source_x", package}, {"source_manifest.rows.source_x", manifest}] =
             Collect.reports(@profile, container, @declaration)

    assert package["row_count"] == 1
    assert package["source"] == "package.rows.source_x"
    assert package["status_counts"] == %{"not_ok" => 1}
    assert package["provenance"] == %{"p" => 1}
    assert [%{"subject" => "s1", "k" => 1}] = package["rows"]
    assert manifest["status_counts"] == %{"ok" => 1}
  end

  test "planner entries search one container under a prefix" do
    mission_state = %{
      "report" => [%{"id" => 1}],
      "result_artifact" => nil,
      "wrapped" => [%{"report" => %{"id" => 2}, "trust_boundary" => "t"}],
      "schema_contract" => "wrapper.v1",
      "x" => %{"id" => 3}
    }

    entries =
      Collect.planner_entries(@profile, mission_state, "mission_state",
        direct: ["report"],
        embedded: ["x"]
      )

    assert [{"mission_state.report[0]", %{"id" => 1}}, {"mission_state.x", %{"id" => 3}}] =
             entries

    assert [{"prior.report", %{"id" => 1}}] =
             Collect.planner_entries(@profile, %{"report" => %{"id" => 1}}, "prior",
               direct: ["report"],
               lists: false
             )

    assert [{"prior.wrapped[0].report", %{"provenance" => %{"trust_boundary" => "t"}}}] =
             Collect.planner_entries(
               @profile,
               %{"wrapped" => [%{"report" => %{}, "trust_boundary" => "t"}]},
               "prior",
               embedded: ["report"]
             )
  end

  test "scope copies equal to the root entry are dropped on request" do
    container = %{
      "state" => %{"report" => %{"rows" => [], "id" => 1}},
      "report" => %{"rows" => [], "id" => 1}
    }

    declaration = Map.put(@declaration, :scope_copies, {:drop, ["state"]})

    assert [{"report", _report}] = Collect.reports(@profile, container, declaration)
  end
end
