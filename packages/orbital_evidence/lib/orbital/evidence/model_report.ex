defmodule Orbital.Evidence.ModelReport do
  @moduledoc """
  Join model-validation records to measured evidence by source and case id.
  A case attributed to several models is a composite comparison. All model
  rows refer to the same content-bound copy of that source.
  """
  alias Orbital.Artifact.{Catalog, Encoding}

  alias Orbital.Assurance.ModelValidation.InputBinding

  @limits [
    "Each comparison covers only its declared configuration and sampled regime.",
    "Coverage of the model's declared regime requires human review.",
    "Numerical agreement is not certification."
  ]
  @geodetic Map.new(
              Orbital.Astro.Environment.GeodeticSamples.source_ids(),
              &{&1, "standard_suite.geodetic"}
            )
  @datasets Map.merge(@geodetic, %{
              "erfa.geometry.geodetic_conversion" => "standard_suite.erfa",
              "cara.pc_circle_sweep" => "standard_suite.cara",
              "cara.linear_conj_duration" => "standard_suite.cara",
              "cara.alfano_2009" => "standard_suite.cara",
              "cara.dilution_maximum" => "standard_suite.cara",
              "cara.nc3d_alfano" => "standard_suite.cara",
              "cara.nc3d_workbook" => "standard_suite.cara",
              "cara.offset_variation" => "standard_suite.cara",
              "cara.pc_test_case_cdms" => "standard_suite.cara",
              "erfa.environment.earth_rotation.cio" => "standard_suite.erfa",
              "erfa.environment.earth_rotation.teme" => "standard_suite.erfa",
              "erfa.environment.frames.equinox" => "standard_suite.erfa",
              "erfa.geometry.wgs84_station" => "standard_suite.erfa",
              "erfa.time.scales" => "standard_suite.erfa",
              "external_truth.orekit_13_1_7.earth_j2_drag_rk4_10s_access_eclipse_6h" =>
                "truth.orekit.leo_j2_drag_access_eclipse",
              "frames.environment.earth_rotation.cio" => "standard_suite.frames",
              "frames.environment.earth_rotation.teme" => "standard_suite.frames",
              "frames.environment.frames.equinox" => "standard_suite.frames",
              "frames.time.scales" => "standard_suite.frames",
              "orekit.dop853" => "truth.orekit.itrf_eop_mission_baseline",
              "orekit.itrf_mission" => "truth.orekit.itrf_eop_mission_baseline",
              "orekit.j2_drag_envelope" => "truth.orekit.j2_drag_envelope",
              "orekit.variational" => "truth.orekit.j2_drag_stm",
              "vallado.sgp4" => "standard_suite.vallado"
            })
  @trajectories ~w(reference_trajectory_comparison.v1 reference_trajectory_comparison.v2)

  def build(records, sources, associations) do
    with true <- MapSet.new(Map.keys(sources)) == MapSet.new(Map.keys(associations)),
         {:ok, links} <- links(records, sources, associations) do
      models =
        Map.new(records, fn {id, claim} ->
          evidence = Map.get(links, id, []) |> Enum.sort_by(&{&1["source"], &1["case"]})
          {id, model(claim, evidence, sources)}
        end)

      bound =
        Map.new(sources, fn {id, source} ->
          {id,
           Map.merge(source, %{
             "artifact_sha256" => Encoding.content_digest(source["artifact"]),
             "case_models" => associations[id]
           })
           |> bind_digest()}
        end)

      {:ok,
       %{
         "schema_contract" => "model_validation_report.v1",
         "schema_version" => 1,
         "models" => models,
         "sources" => bound,
         "known_limits" => @limits,
         "status" =>
           if(Enum.any?(models, fn {_, row} -> failed?(row) end), do: "fail", else: "pass")
       }}
    else
      false -> {:error, :source_association_mismatch}
      error -> error
    end
  end

  defp bind_digest(%{"case_inputs" => _} = source) do
    payload = Map.take(source, ~w(artifact_sha256 case_inputs reference_data_checks))
    Map.put(source, "input_binding_sha256", Encoding.content_digest(payload))
  end

  defp bind_digest(source), do: source

  defp bindings(
         %{"case_inputs" => inputs, "reference_data_checks" => %{"findings" => findings}},
         cases
       ) do
    InputBinding.bind(Enum.map(cases, &elem(&1, 0)), inputs, findings)
  end

  defp bindings(source, _)
       when is_map_key(source, "case_inputs") or is_map_key(source, "reference_data_checks"),
       do: {:error, :invalid_input_binding}

  defp bindings(_, _), do: {:ok, %{}}

  defp links(records, sources, associations) do
    Enum.reduce_while(sources, {:ok, %{}}, fn {id, source}, {:ok, acc} ->
      with :ok <- dataset_binding(id, source),
           {:ok, cases} <- source_cases(source),
           :ok <- validate_links(cases, associations[id], records, source),
           {:ok, bound} <- bindings(source, cases),
           :ok <- declared_roles(bound, associations[id], records) do
        links =
          for {case_id, status} <- cases, model <- associations[id][case_id], reduce: acc do
            acc ->
              entry = link(id, case_id, status, source, associations[id][case_id] -- [model])
              entry = Map.merge(entry, Map.get(bound, case_id, %{}))
              Map.update(acc, model, [entry], &[entry | &1])
          end

        {:cont, {:ok, links}}
      else
        error -> {:halt, {:error, {id, error}}}
      end
    end)
  end

  defp declared_roles(bound, associations, records) do
    valid =
      Enum.all?(bound, fn {id, binding} ->
        roles = Enum.flat_map(associations[id], &List.wrap(records[&1]["input_roles"]))
        Enum.all?(binding["inputs"], &(&1["role"] in roles))
      end)

    if valid, do: :ok, else: {:error, :undeclared_case_input}
  end

  defp source_cases(%{
         "kind" => "external_fixture",
         "artifact" => summary,
         "reference_tool" => %{"name" => name, "version" => version}
       })
       when is_binary(name) and name != "" and is_binary(version) and version != "" do
    if Orbital.Evidence.ModelReport.FixtureSummary.valid?(summary),
      do: {:ok, [{summary["fixture_id"], summary["status"]}]},
      else: {:error, :invalid_external_fixture}
  end

  defp source_cases(%{"kind" => kind, "artifact" => %{"schema_contract" => contract} = artifact})
       when contract in @trajectories or contract == "validation_reference_report.v1" do
    with {:ok, _} <- Catalog.validate(artifact) do
      case {kind, contract} do
        {"trajectory", c} when c in @trajectories ->
          {:ok, Enum.map(artifact["cases"], &{&1["id"], &1["status"]})}

        {"curated", "validation_reference_report.v1"} ->
          {:ok, [{artifact["fixture_id"], artifact["status"]}]}

        _ ->
          {:error, :unsupported_source}
      end
    end
  end

  defp source_cases(_), do: {:error, :invalid_source}

  defp validate_links(cases, associations, records, source) when is_map(associations) do
    ids = Enum.map(cases, &elem(&1, 0)) |> Enum.sort()

    cond do
      ids == [] or ids != Enum.sort(Map.keys(associations)) ->
        {:error, :case_association_mismatch}

      not Enum.all?(Map.values(associations), fn models ->
        is_list(models) and models != [] and models == Enum.uniq(models) and
            Enum.all?(models, &Map.has_key?(records, &1))
      end) ->
        {:error, :invalid_model_association}

      source["kind"] != "curated" and
          not Enum.all?(List.flatten(Map.values(associations)), fn model ->
            source["dataset"] in records[model]["datasets"] and
                integral_bound?(source["artifact"], records[model]["datasets"])
          end) ->
        {:error, :unbound_model_dataset}

      (source["kind"] == "curated" or
         (source["kind"] == "external_fixture" and Map.has_key?(source["artifact"], "model_id"))) and
          Map.values(associations) != [[source["artifact"]["model_id"]]] ->
        {:error, :fixture_model_mismatch}

      true ->
        :ok
    end
  end

  defp validate_links(_, _, _, _), do: {:error, :invalid_associations}

  defp integral_bound?(%{"fixture_id" => "cara.pc_circle_sweep"} = summary, datasets) do
    ref = Orbital.Evidence.Truth.reference("truth.probability")
    summary["integral_dataset"] == ref and ref in datasets
  end

  defp integral_bound?(_, _), do: true

  defp dataset_binding(id, %{"kind" => "curated"} = source) do
    if Map.has_key?(@datasets, id) or Map.has_key?(source, "dataset"),
      do: {:error, :unexpected_dataset},
      else: :ok
  end

  defp dataset_binding(id, %{"dataset" => ref, "artifact" => %{"dataset" => ref}}) do
    case Map.fetch(@datasets, id) do
      {:ok, key} ->
        if Orbital.Evidence.Truth.reference(key) == ref,
          do: :ok,
          else: {:error, :invalid_dataset_reference}

      :error ->
        {:error, :unknown_source}
    end
  end

  defp dataset_binding(_, _), do: {:error, :invalid_dataset_reference}

  defp link(id, case_id, status, source, others) do
    entry = %{
      "source" => id,
      "case" => case_id,
      "status" => status,
      "kind" => source["kind"],
      "with" => others
    }

    if source["kind"] == "curated",
      do: Map.put(entry, "fixture_checks", length(source["artifact"]["checks"])),
      else: entry
  end

  defp model(claim, evidence, sources) do
    status =
      cond do
        not Orbital.Evidence.ModelReport.Scope.valid?(claim, evidence, sources) -> "fail"
        evidence == [] -> "no_evidence"
        Enum.any?(evidence, &(&1["status"] == "fail")) -> "fail"
        true -> "pass"
      end

    external = Enum.reject(evidence, &(&1["kind"] == "curated"))

    outcomes =
      evidence
      |> Enum.flat_map(&Map.get(&1, "findings", []))
      |> Enum.frequencies_by(& &1["outcome"])

    isolated = Enum.count(external, &(&1["with"] == []))

    %{
      "claim" => Map.put(claim, "schema_contract", "validation_record.v1"),
      "evidence" => evidence,
      "evidence_status" => status,
      "external_comparisons" => length(external),
      "isolated_external" => isolated,
      "composite_external" => length(external) - isolated,
      "input_warnings" => Map.get(outcomes, "warn", 0),
      "input_failures" => Map.get(outcomes, "fail", 0),
      "curated_checks" => Enum.sum(Enum.map(evidence, &Map.get(&1, "fixture_checks", 0)))
    }
  end

  defp failed?(row),
    do:
      row["evidence_status"] == "fail" or
        (row["claim"]["validation_level"] == "validated" and row["external_comparisons"] == 0)

  def markdown(report) do
    rows =
      for {id, row} <- Enum.sort(report["models"]) do
        regions = get_in(row, ["claim", "scope", "regions"])

        scope =
          case regions do
            nil -> "—"
            [_] -> "1 sample region"
            _ -> "#{length(regions)} sample regions"
          end

        "| `#{id}` | #{scope} | #{row["claim"]["validation_level"]} | #{row["evidence_status"]} | #{row["isolated_external"]} | #{row["composite_external"]} | #{row["curated_checks"]} | #{row["input_warnings"]} | #{row["input_failures"]} |"
      end

    Enum.join(
      [
        "# Model validation evidence",
        "",
        "Report status **#{report["status"]}**. The [JSON report](../packages/orbital_fixtures/study_results/model_validation_report.json) contains each model’s declared regime and the source cases, policies and residuals.",
        "",
        "| Model | Sample scope | Declared level | Evidence | Isolated external | Composite external | Curated checks | Input warnings | Input failures |",
        "|---|---|---|---|---:|---:|---:|---:|---:|"
      ] ++ rows ++ ["", Enum.join(report["known_limits"], " "), ""] ++ residuals(report),
      "\n"
    )
  end

  defp residuals(report) do
    for {id, row} <- Enum.sort(report["models"]),
        row["claim"]["scope"] != nil,
        sources =
          for(
            %{"kind" => "external_fixture", "source" => key} <- row["evidence"],
            source = report["sources"][key],
            is_map(source["parameters"]),
            do: {key, source}
          ),
        sources != [],
        reduce: [] do
      acc ->
        tables =
          Enum.flat_map(sources, fn {key, source} ->
            params =
              for {k, v} <- Enum.sort(source["parameters"]),
                  do: "`#{k}` #{JSON.encode!(v)}"

            groups =
              for {field, g} <- Enum.sort(source["artifact"]["groups"]) do
                status = if g["failed"] == 0, do: "pass", else: "fail"

                "| `#{field}` | #{g["count"]} | #{g["max_error"] || "—"} | #{g["tolerance"]} | #{status} |"
              end

            [
              "### `#{key}`",
              "",
              Enum.join(params, ", "),
              "",
              "| Residual | Count | Max error | Tolerance | Status |",
              "|---|---:|---:|---:|---|"
            ] ++ groups ++ [""] ++ spread(source["artifact"])
          end)

        acc ++ ["## `#{id}`", "", row["claim"]["covered_regime"], ""] ++ tables
    end
  end

  defp spread(%{"reference_spread" => values}) do
    rows =
      for r <- values,
          do:
            "| #{r["case"]} | #{r["radius_km"]} | #{r["published"]} | #{r["independent"]} | #{r["relative_spread"] || "—"} |"

    [
      "### Reference probability spread",
      "",
      "The sweep has dispersions of 18.6 m and 123 km. These reference differences are informational. The independent integral grades the model. Relative spread is undefined at zero.",
      "",
      "| Case | Radius (km) | Published PcCircle | Independent integral | Relative spread |",
      "|---|---:|---:|---:|---:|"
    ] ++ rows ++ [""]
  end

  defp spread(_), do: []
end
