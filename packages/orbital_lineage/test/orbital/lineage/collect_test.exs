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

  describe "declaration options" do
    test "direct key groups are looked up in turn, each group in every scope" do
      container = %{
        "state" => %{"a" => %{"rows" => []}, "b" => %{"rows" => []}},
        "a" => %{"rows" => []}
      }

      declaration = %{
        direct: {:groups, [["b"], ["a"]]},
        artifact_fields: [],
        rules: [{:report, [{:rows, [nil]}]}]
      }

      assert ["state.b", "state.a", "a"] =
               @profile |> Collect.reports(container, declaration) |> Enum.map(&elem(&1, 0))
    end

    test "predicates combine fields, contracts and keys" do
      declaration = %{
        direct: ["r"],
        artifact_fields: [],
        rules: [
          {:report,
           [
             {:all,
              [
                {:contract, [nil, "r.v1"]},
                [{:present, ["status"]}, {:keys, ["error_count"]}, {:list, ["items"]}]
              ]}
           ]}
        ]
      }

      reports = fn report -> Collect.reports(@profile, %{"r" => report}, declaration) end

      assert [_] = reports.(%{"status" => "ok"})
      assert [_] = reports.(%{"error_count" => 0, "schema_contract" => "r.v1"})
      assert [_] = reports.(%{"items" => []})
      assert [] = reports.(%{"status" => ""})
      assert [] = reports.(%{"status" => "ok", "schema_contract" => "other.v1"})
    end

    test "a summary rule maps the summary before naming its source" do
      declaration = %{
        direct: ["r"],
        artifact_fields: [],
        rules: [
          {:as_summary, {:list, ["review_rows"]}, &Map.put(&1, "rows", &1["review_rows"])},
          {:report, [{:rows, [nil, "s.v1"]}]}
        ]
      }

      container = %{"r" => %{"review_rows" => [1], "model" => "m", "schema_contract" => "s.v1"}}

      assert [{"r", report}] = Collect.reports(@profile, container, declaration)
      assert report["rows"] == [1]
      assert report["source_summary_model"] == "m"
      assert report["source_summary_schema_contract"] == "s.v1"
    end

    test "further sources have their own inherit policy, the first ones are collected first" do
      container = %{
        "wrapped" => %{"trust_boundary" => "wrap", "a" => %{"rows" => []}, "b" => %{"rows" => []}},
        "b" => %{"rows" => [], "id" => "direct_b"}
      }

      declaration = %{
        direct: ["a"],
        artifact_fields: ["a"],
        rules: [{:report, [{:rows, [nil]}]}],
        also: [
          %{
            direct: ["b"],
            artifact_fields: ["b"],
            inherit: fn report, artifact -> Map.put(report, "own", artifact["trust_boundary"]) end,
            rules: [{:report, [{:rows, [nil]}]}]
          }
        ]
      }

      assert [{"wrapped.a", a}, {"b", %{"id" => "direct_b"}}, {"wrapped.b", b}] =
               Collect.reports(@profile, container, declaration)

      assert a["provenance"] == %{"trust_boundary" => "wrap"}
      assert b["own"] == "wrap"
    end

    test "review rows run through default functions, a row function and the report options" do
      rows = [
        %{"review_type" => "x_review", "subject_id" => "s1", "status" => "Open"},
        %{"review_type" => "x_review", "subject_id" => "s2", "status" => "open"},
        %{"review_type" => "x_review", "status" => "done", "drop" => true}
      ]

      declaration = %{
        direct: [],
        artifact_fields: [],
        rules: [{:report, [{:list, ["items"]}]}],
        review: %{
          type: "x_review",
          action: "review_x",
          rows_key: "source_x",
          defaults: [
            {"subject", ["subject", "subject_id"]},
            {"flag", [{:fun, fn row -> row["status"] == "done" end}]}
          ],
          row: &if(&1["drop"], do: nil, else: &1),
          report: %{
            fields: %{"schema_contract" => "report.v1"},
            rows: {"items", "item_count"},
            counts: [{"by_status", "status"}, {"raw_status", "status", :values}],
            extra: fn rows, source -> %{"source" => %{"from" => source}, "n" => length(rows)} end
          }
        }
      }

      container = %{"package" => %{"rows" => rows, "trust_boundary" => "tb"}}

      assert [{"package.rows.source_x", report}] =
               Collect.reports(@profile, container, declaration)

      assert report["item_count"] == 2
      assert [%{"subject" => "s1", "flag" => false}, %{"subject" => "s2"}] = report["items"]
      assert report["by_status"] == %{"open" => 2}
      assert report["raw_status"] == %{"Open" => 1, "open" => 1}
      assert report["source"] == %{"from" => "package.rows.source_x"}
      assert report["trust_boundary"] == "tb"
    end

    test "a family may inherit its own policy and build its own entries" do
      declaration = %{
        direct: ["r"],
        artifact_fields: [:artifact],
        entries: fn path, value ->
          Collect.map_entries(path, value, &{&1, Map.put(&2, "seen", true)})
        end,
        report?: [{:list, ["rows"]}],
        inherit: fn report, _artifact -> Map.put(report, "inherited", true) end
      }

      container = %{"wrapped" => %{"rows" => []}, "r" => [%{"rows" => []}]}

      assert [{"wrapped", %{"inherited" => true}}] =
               Collect.reports(@profile, container, declaration)
    end
  end

  describe "planner entries" do
    @planner_container %{
      "r" => %{"id" => "direct"},
      "wrapped" => %{"schema_contract" => "self.v1", "trust_boundary" => "tb", "id" => "self"}
    }

    test "an artifact of the self contract is itself the report" do
      assert [
               {"mission_state.wrapped",
                %{"id" => "self", "provenance" => %{"trust_boundary" => "tb"}}}
             ] =
               Collect.planner_entries(@profile, @planner_container, "mission_state",
                 embedded: ["r"],
                 self: {"self.v1", :inherit}
               )
    end

    test "suffix, transform and keep apply to every report" do
      assert [{"p.r.sfx", %{"id" => "direct", "t" => 1}}] =
               Collect.planner_entries(@profile, @planner_container, "p",
                 direct: ["r"],
                 suffix: ".sfx",
                 transform: &Map.put(&1, "t", 1),
                 keep: &(&1["id"] == "direct")
               )

      assert [] =
               Collect.planner_entries(@profile, @planner_container, "p",
                 direct: ["r"],
                 keep: &(&1["id"] == "x")
               )
    end
  end
end
