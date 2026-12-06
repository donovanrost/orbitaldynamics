defmodule OrbitalDynamics.CampaignEvidence.Families.ValidationSafetyCase.Provenance do
  @moduledoc """
  The provenance stage of the validation safety case family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  alias Orbital.Lineage.Project

  @prefix "source_report_validation_safety_case_"

  @counts ~w(
    model_accepted_count model_review_required_count model_blocked_count unknown_model_count
    readiness_review_required_count readiness_blocked_count ready_for_import_count
    quality_gate_review_count quality_gate_blocked_count schema_error_count
    schema_warning_count schema_validation_report_count schema_validation_failed_report_count
    fixture_passed_count fixture_failed_count
  )
  @maps ~w(
    status_counts evidence_status_counts input_contract_counts evidence_refs_by_status
    evidence_refs_by_contract
  )
  # {evidence count field (also the fallback summary field), evidence status}
  @evidence_statuses [
    {"accepted_evidence_count", "accepted_for_use"},
    {"review_required_evidence_count", "review_required"},
    {"blocked_evidence_count", "blocked"}
  ]
  # Evidence maps in the order they are tried when counting evidence rows.
  @evidence_maps ~w(
    evidence_status_counts evidence_refs_by_status evidence_refs_by_contract input_contract_counts
  )
  @blocked_counts ~w(
    blocked_evidence_count model_blocked_count readiness_blocked_count quality_gate_blocked_count
  )
  @schema_counts ~w(schema_error_count schema_warning_count schema_validation_failed_report_count)
  @review_counts ~w(
    review_required_evidence_count blocked_evidence_count model_review_required_count
    model_blocked_count readiness_review_required_count readiness_blocked_count
    quality_gate_review_count quality_gate_blocked_count schema_error_count
    schema_warning_count schema_validation_failed_report_count fixture_failed_count
  )
  # Evidence counts are only reported when the family summary carries one of their sources.
  @evidence_count_sources ~w(
    row_count evidence_count evidence_status_counts evidence_refs_by_status
    evidence_refs_by_contract input_contract_counts
  )
  @evidence_status_sources ~w(evidence_status_counts evidence_refs_by_status)

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "validation_safety_case_summary",
      name: "validation_safety_case",
      replay: %{
        contract: "validation_safety_case_summary.v2",
        assumptions: ["safety_case_certification", "model_certification", :import_approval],
        steps: [
          {:copy, Enum.map(@counts, &{&1, :integer}) ++ Enum.map(@maps, &{&1, :map})},
          {:fun,
           fn summary, _fields ->
             @evidence_statuses
             |> Map.new(fn {field, status} ->
               {field, evidence_status_count(summary, status, field)}
             end)
             |> Map.put("source_report_row_count", evidence_count(summary, "row_count"))
           end}
        ],
        flags: [
          {:blocking,
           [
             {:positive_sum, @blocked_counts},
             {:positive_at, "status_counts", "blocked"},
             {:positive_at, "evidence_status_counts", "blocked"},
             {:fun, &refs_at?(&1, "blocked")}
           ]},
          {:schema, [{:positive_sum, @schema_counts}, {:fun, &contract_pressure?(&1, "schema")}]},
          {:fixture,
           [{:positive, "fixture_failed_count"}, {:fun, &contract_pressure?(&1, "fixture")}]},
          {"branch_local_review_pressure",
           [
             {:positive_sum, @review_counts},
             {:flag, :blocking},
             {:flag, :schema},
             {:flag, :fixture},
             {:positive_at, "status_counts", "review_required"},
             {:positive_at, "evidence_status_counts", "review_required"},
             {:fun, &refs_at?(&1, "review_required")}
           ]},
          {"branch_local_blocking_pressure", [{:flag, :blocking}]},
          {"branch_local_schema_pressure", [{:flag, :schema}]},
          {"branch_local_fixture_pressure", [{:flag, :fixture}]}
        ]
      },
      projection: %{
        prefix: @prefix,
        branch: true,
        identity: true,
        flags: ~w(
          branch_local_review_pressure branch_local_blocking_pressure branch_local_schema_pressure
          branch_local_fixture_pressure
        ),
        fields:
          Enum.map(
            ~w(status_counts evidence_status_counts input_contract_counts),
            &{&1, :merge_count_maps}
          ) ++
            Enum.map(
              ~w(evidence_refs_by_status evidence_refs_by_contract),
              &{&1, :merge_string_list_maps}
            ) ++
            Enum.map(@counts, &{&1, :count})
      },
      also: &evidence_fields(Map.get(&1, "validation_safety_case_summary"))
    }
  end

  defp refs_at?(fields, status),
    do: Map.get(fields["evidence_refs_by_status"], status, []) != []

  # A contract whose name contains `token` has evidence counted or referenced.
  defp contract_pressure?(fields, token) do
    Enum.any?(fields["input_contract_counts"], fn
      {contract, count} when is_binary(contract) ->
        String.contains?(contract, token) and Project.integer(%{"count" => count}, "count") > 0

      _entry ->
        false
    end) or
      Enum.any?(fields["evidence_refs_by_contract"], fn
        {contract, refs} when is_binary(contract) and is_list(refs) ->
          String.contains?(contract, token) and refs != []

        _entry ->
          false
      end)
  end

  defp evidence_fields(summary) do
    @evidence_statuses
    |> Map.new(fn {field, status} ->
      {@prefix <> field,
       when_sourced(
         summary,
         [field | @evidence_status_sources],
         &evidence_status_count(&1, status, field)
       )}
    end)
    |> Map.put(
      @prefix <> "evidence_count",
      when_sourced(summary, @evidence_count_sources, &evidence_count(&1, "row_count"))
    )
  end

  defp when_sourced(%{} = summary, sources, count) do
    if Enum.any?(sources, &Map.has_key?(summary, &1)), do: count.(summary)
  end

  defp when_sourced(_summary, _sources, _count), do: nil

  defp evidence_count(summary, fallback_field) do
    Enum.find_value(@evidence_maps, fn field ->
      case Map.get(summary, field) do
        %{} = map -> {:ok, evidence_map_count(field, map)}
        _map -> false
      end
    end)
    |> case do
      {:ok, count} -> count
      nil -> Project.integer(summary, fallback_field)
    end
  end

  defp evidence_status_count(summary, status, fallback_field) do
    cond do
      is_map(Map.get(summary, "evidence_status_counts")) ->
        Project.integer(Map.get(summary, "evidence_status_counts"), status)

      is_map(Map.get(summary, "evidence_refs_by_status")) ->
        summary |> Map.get("evidence_refs_by_status") |> Map.get(status, []) |> list_length()

      true ->
        Project.integer(summary, fallback_field)
    end
  end

  defp evidence_map_count(field, counts)
       when field in ["evidence_status_counts", "input_contract_counts"] do
    counts
    |> Map.values()
    |> Enum.map(&Project.integer(%{"count" => &1}, "count"))
    |> Enum.sum()
  end

  defp evidence_map_count(_field, refs_by_key) do
    refs_by_key
    |> Enum.flat_map(fn {_key, refs} -> if is_list(refs), do: refs, else: [] end)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> length()
  end

  defp list_length(values) when is_list(values), do: length(values)
  defp list_length(_values), do: 0
end
