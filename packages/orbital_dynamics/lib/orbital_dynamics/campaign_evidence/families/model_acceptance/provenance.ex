defmodule OrbitalDynamics.CampaignEvidence.Families.ModelAcceptance.Provenance do
  @moduledoc """
  The provenance stage of the model acceptance family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  alias Orbital.Lineage.Project

  @model_id_maps ~w(model_ids_by_status model_ids_by_validation_level model_ids_by_intended_use)
  @maps ~w(intended_use_counts status_counts) ++ @model_id_maps

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "model_acceptance_report",
      name: "model_acceptance",
      replay: %{
        contract: "model_acceptance_report.v1",
        assumptions: ["model_certification", :import_approval],
        steps: [
          {:copy,
           Enum.map(@maps, &{&1, :map}) ++
             [{"source_report_record_count", :integer, "record_count"}]},
          {:fun, fn summary, _fields -> counts(summary) end},
          {:fun, fn summary, _fields -> pressure(summary) end}
        ]
      },
      projection: %{
        prefix: "source_report_model_acceptance_",
        branch: true,
        identity: true,
        flags: ~w(
          branch_local_review_pressure branch_local_blocking_pressure
          branch_local_unknown_model_pressure
        ),
        fields:
          Enum.map(
            ~w(record_count model_count accepted_count review_required_count blocked_count
               unknown_model_count),
            &{&1, :count}
          ) ++
            Enum.map(
              ~w(intended_use_counts status_counts validation_level_counts),
              &{&1, :merge_count_maps}
            ) ++ Enum.map(@model_id_maps, &{&1, :merge_string_list_maps})
      }
    }
  end

  # The pressure flags (the replay summary's and the source report fields' alike).
  defp pressure(summary) do
    status_counts = Map.get(summary, "status_counts", %{})
    validation_level_counts = validation_level_counts(summary)
    model_ids_by_status = Map.get(summary, "model_ids_by_status", %{})
    model_ids_by_validation_level = Map.get(summary, "model_ids_by_validation_level", %{})

    blocking =
      status_count(summary, "blocked") > 0 or Project.integer(status_counts, "blocked") > 0 or
        Map.get(model_ids_by_status, "blocked", []) != []

    unknown =
      validation_level_count(summary, "unknown") > 0 or
        Project.integer(validation_level_counts, "unknown") > 0 or
        Map.get(model_ids_by_validation_level, "unknown", []) != []

    review =
      status_count(summary, "review_required") > 0 or blocking or unknown or
        Project.integer(status_counts, "review_required") > 0 or
        Map.get(model_ids_by_status, "review_required", []) != []

    %{
      "branch_local_review_pressure" => review,
      "branch_local_blocking_pressure" => blocking,
      "branch_local_unknown_model_pressure" => unknown
    }
  end

  defp counts(summary) do
    %{
      "source_report_row_count" => model_id_count(summary, "row_count"),
      "model_count" => model_id_count(summary, "model_count"),
      "accepted_count" => status_count(summary, "accepted"),
      "review_required_count" => status_count(summary, "review_required"),
      "blocked_count" => status_count(summary, "blocked"),
      "unknown_model_count" => validation_level_count(summary, "unknown"),
      "validation_level_counts" => validation_level_counts(summary)
    }
  end

  # The distinct model ids across the model id maps when any is present, else `field`.
  defp model_id_count(summary, field) do
    case Enum.find(@model_id_maps, &is_map(Map.get(summary, &1))) do
      nil ->
        Project.integer(summary, field)

      model_id_map ->
        summary
        |> Map.fetch!(model_id_map)
        |> Enum.flat_map(fn {_key, values} -> if is_list(values), do: values, else: [] end)
        |> Enum.reject(&(&1 in [nil, ""]))
        |> Enum.map(&to_string/1)
        |> Enum.uniq()
        |> length()
    end
  end

  defp status_count(summary, status) do
    case Map.get(summary, "model_ids_by_status") do
      %{} = model_ids -> model_ids |> Map.get(status, []) |> list_length()
      _model_ids -> Project.integer(summary, "#{status}_count")
    end
  end

  defp validation_level_count(summary, level) do
    case Map.get(summary, "model_ids_by_validation_level") do
      %{} = model_ids -> model_ids |> Map.get(level, []) |> list_length()
      _model_ids -> Project.integer(summary, "unknown_model_count")
    end
  end

  defp validation_level_counts(summary) do
    case Map.get(summary, "model_ids_by_validation_level") do
      %{} = model_ids ->
        model_ids
        |> Enum.map(fn {key, values} -> {to_string(key), list_length(values)} end)
        |> Enum.reject(fn {_key, count} -> count == 0 end)
        |> Map.new()

      _model_ids ->
        case Map.get(summary, "validation_level_counts") do
          %{} = counts -> counts
          _counts -> %{}
        end
    end
  end

  defp list_length(values) when is_list(values), do: length(values)
  defp list_length(_values), do: 0
end
