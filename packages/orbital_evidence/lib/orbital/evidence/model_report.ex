defmodule Orbital.Evidence.ModelReport do
  @moduledoc """
  Join model-validation records to measured evidence by source and case id.
  A case attributed to several models is a composite comparison. All model
  rows refer to the same content-bound copy of that source.
  """
  alias Orbital.Artifact.{Catalog, Encoding}

  @limits [
    "Each comparison covers only its declared configuration and sampled regime.",
    "Coverage of the model's declared regime requires human review.",
    "Numerical agreement is not certification."
  ]
  @trajectories ~w(reference_trajectory_comparison.v1 reference_trajectory_comparison.v2)

  def build(records, sources, associations) do
    with true <- MapSet.new(Map.keys(sources)) == MapSet.new(Map.keys(associations)),
         {:ok, links} <- links(records, sources, associations) do
      models =
        Map.new(records, fn {id, claim} ->
          evidence = Map.get(links, id, []) |> Enum.sort_by(&{&1["source"], &1["case"]})
          {id, model(claim, evidence)}
        end)

      bound =
        Map.new(sources, fn {id, source} ->
          {id,
           Map.merge(source, %{
             "artifact_sha256" => Encoding.content_digest(source["artifact"]),
             "case_models" => associations[id]
           })}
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

  defp links(records, sources, associations) do
    Enum.reduce_while(sources, {:ok, %{}}, fn {id, source}, {:ok, acc} ->
      with {:ok, cases} <- source_cases(source),
           :ok <- validate_links(cases, associations[id], records, source) do
        links =
          for {case_id, status} <- cases, model <- associations[id][case_id], reduce: acc do
            acc ->
              entry = link(id, case_id, status, source)
              Map.update(acc, model, [entry], &[entry | &1])
          end

        {:cont, {:ok, links}}
      else
        error -> {:halt, {:error, {id, error}}}
      end
    end)
  end

  defp source_cases(%{"kind" => kind, "artifact" => %{"schema_contract" => contract} = artifact})
       when contract in @trajectories or contract == "validation_reference_report.v1" do
    with {:ok, _} <- Catalog.validate(artifact) do
      case {kind, contract} do
        {"trajectory", c} when c in @trajectories ->
          {:ok, Enum.map(artifact["cases"], &{&1["id"], &1["status"]})}

        {"external_fixture", "validation_reference_report.v1"} ->
          external_fixture_cases(artifact)

        {"curated", "validation_reference_report.v1"} ->
          {:ok, [{artifact["fixture_id"], artifact["status"]}]}

        _ ->
          {:error, :unsupported_source}
      end
    end
  end

  defp source_cases(_), do: {:error, :invalid_source}

  defp external_fixture_cases(%{"bundle_identity" => identity, "checks" => [_ | _]} = artifact)
       when is_map(identity) do
    if Enum.all?(~w(manifest_sha256 source_identity_sha256 result_sha256), fn key ->
         is_binary(identity[key]) and Regex.match?(~r/^[0-9a-f]{64}$/, identity[key])
       end),
       do: {:ok, [{artifact["fixture_id"], artifact["status"]}]},
       else: {:error, :invalid_bundle_identity}
  end

  defp external_fixture_cases(_), do: {:error, :invalid_external_fixture}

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

      source["kind"] == "curated" and
          Map.values(associations) != [[source["artifact"]["model_id"]]] ->
        {:error, :fixture_model_mismatch}

      true ->
        :ok
    end
  end

  defp validate_links(_, _, _, _), do: {:error, :invalid_associations}

  defp link(id, case_id, status, source) do
    %{
      "source" => id,
      "case" => case_id,
      "status" => status,
      "kind" => source["kind"],
      "fixture_checks" =>
        if(source["kind"] == "curated", do: length(source["artifact"]["checks"]), else: 0)
    }
  end

  defp model(claim, evidence) do
    status =
      cond do
        evidence == [] -> "no_evidence"
        Enum.any?(evidence, &(&1["status"] == "fail")) -> "fail"
        true -> "pass"
      end

    %{
      "claim" => Map.put(claim, "schema_contract", "validation_record.v1"),
      "evidence" => evidence,
      "evidence_status" => status,
      "external_comparisons" => Enum.count(evidence, &(&1["kind"] != "curated")),
      "curated_checks" => Enum.sum(Enum.map(evidence, & &1["fixture_checks"]))
    }
  end

  defp failed?(row),
    do:
      row["evidence_status"] == "fail" or
        (row["claim"]["validation_level"] == "validated" and row["external_comparisons"] == 0)

  def markdown(report) do
    rows =
      for {id, row} <- Enum.sort(report["models"]) do
        "| `#{id}` | #{row["claim"]["validation_level"]} | #{row["evidence_status"]} | #{row["external_comparisons"]} | #{row["curated_checks"]} |"
      end

    Enum.join(
      [
        "# Model validation evidence",
        "",
        "Report status **#{report["status"]}**. The [JSON report](../packages/orbital_fixtures/study_results/model_validation_report.json) contains each model’s declared regime and the source cases, policies and residuals.",
        "",
        "| Model | Declared level | Evidence | External cases | Curated checks |",
        "|---|---|---|---:|---:|"
      ] ++ rows ++ ["", Enum.join(report["known_limits"], " "), ""],
      "\n"
    )
  end
end
