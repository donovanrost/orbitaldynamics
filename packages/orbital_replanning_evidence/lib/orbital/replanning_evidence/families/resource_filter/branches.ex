defmodule Orbital.ReplanningEvidence.Families.ResourceFilter.Branches do
  @moduledoc """
  The branches stage of the resource filter family: a derived branch for every candidate a
  resource filter suppressed because a resource was unavailable or its margin was below policy.

  The branch shape, its disambiguation and the event fields are declared
  (`Orbital.Lineage.Branch`, `Orbital.Lineage.Rows`); which suppression reasons are pressure and
  which resource margin they concern is the `@pressures` table. The resource suppression fanout
  of contact allocation rows builds the same branches through `build/2`.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.{Branch, Rows}
  alias Orbital.ReplanningEvidence.Families.BranchRows

  alias Orbital.ReplanningEvidence.Families.OperationalReadiness.SourceReports,
    as: OperationalReadinessSourceReports

  alias Orbital.CampaignEvidence.ScalarValues

  @prefix "derived_resource_filter_pressure_"

  @pressures %{
    "spacecraft_unavailable" => {:availability, "spacecraft_available"},
    "fuel_margin_below_policy" => {:margin, "fuel_margin"},
    "payload_unavailable" => {:availability, "payload_available"},
    "spacecraft_degraded_payload_unavailable" => {:availability, "payload_available"},
    "power_margin_below_observe_policy" => {:margin, "power_margin"},
    "storage_margin_below_observe_policy" => {:margin, "storage_margin"},
    "antenna_unavailable" => {:availability, "antenna_available"},
    "power_margin_below_downlink_policy" => {:margin, "power_margin"},
    "downlink_margin_below_policy" => {:margin, "downlink_margin"},
    "thermal_margin_below_policy" => {:margin, "thermal_margin_c"}
  }

  # The policy fields a margin's threshold is read from, in order, on the row and then on the
  # policy of the report.
  @thresholds %{
    "fuel_margin" => ["min_activity_fuel_margin"],
    "power_margin" => ["min_observe_power_margin", "min_downlink_power_margin"],
    "storage_margin" => ["min_observe_storage_margin"],
    "downlink_margin" => ["min_downlink_margin"],
    "thermal_margin_c" => ["min_activity_thermal_margin_c"]
  }

  @doc "The branch declaration (see `Orbital.Lineage.Branch`)."
  def branch_declaration do
    %{
      id: {@prefix, [{:fun, &suppressed_reason/1}, {:fun, &candidate_id/1}]},
      label: {"Derived resource filter pressure ", {:fun, &candidate_id/1}},
      metadata: [
        {"suppressed_reason", "suppressed_reason"},
        {"resource_source_quality", "resource_source_quality"},
        {"resource_trust_boundary_status", "resource_trust_boundary_status"}
      ],
      disambiguation: %{
        only_prefix: @prefix,
        base_key: "resource_filter_branch_base_id",
        identity_key: "resource_filter_branch_identity",
        identity:
          {:join,
           ~w(feedback_source source_activity_id source_activity_ids resource_field starts_at_s ends_at_s trust_boundary)},
        duplicate_pass: true
      }
    }
  end

  @doc "The branches of the collected reports (`[{path, report}]`)."
  def from_reports(entries) do
    BranchRows.suppressed_candidates(entries, &build/2, fn report ->
      %{"_source_report_policy" => Map.get(report, "policy") || %{}}
    end)
  end

  @doc "The branches (none or one) of a suppressed candidate row found at `source_path`."
  def build(row, source_path) do
    if ScalarValues.stable_id_string?(candidate_id(row)) do
      Branch.build(branch_declaration(), row, pressure_event(row, source_path), source_path)
    else
      []
    end
  end

  @doc "Gives branches that share an id distinct ids."
  def disambiguate(branches), do: Branch.disambiguate(branches, branch_declaration())

  defp suppressed_reason(row), do: Map.get(row, "suppressed_reason", "suppressed")
  defp candidate_id(row), do: row["activity_id"] || row["contact_id"] || row["id"]

  ## Events

  defp pressure_event(row, source_path) do
    case Map.get(@pressures, row["suppressed_reason"]) do
      {:availability, field} -> event_of(row, source_path, availability_spec(field))
      {:margin, field} -> margin_event(row, source_path, field)
      nil -> nil
    end
  end

  defp margin_event(row, source_path, field) do
    case margin_value(row, field) do
      nil ->
        nil

      value ->
        row
        |> event_of(source_path, margin_spec(field), %{margin: value})
        |> Map.merge(OperationalReadinessSourceReports.operator_training_context(row))
        |> Encoding.compact_map()
    end
  end

  defp event_of(row, source_path, spec, env \\ %{}),
    do: Rows.build(spec, row, Map.put(env, :source_path, source_path))

  defp base_computed(type, field) do
    candidate = {:fun, &candidate_id/1}

    [
      {"type", {:const, type}},
      {"scenario_id", {:first, ["scenario_id", "spacecraft_id"]}},
      {"spacecraft_id", {:first, ["spacecraft_id", "scenario_id"]}},
      {"resource_field", {:const, field}},
      {"starts_at_s",
       {:map, &ScalarValues.numeric_or_nil/1, {:first, ["starts_at_s", "start_s"]}}},
      {"ends_at_s", {:map, &ScalarValues.numeric_or_nil/1, {:first, ["ends_at_s", "end_s"]}}},
      {"source_activity_id", candidate},
      {"source_activity_ids", {:map, &List.wrap/1, candidate}},
      {"suppressed_reason", "suppressed_reason"},
      {"source_quality", "resource_source_quality"},
      {"resource_trust_boundary_status", "resource_trust_boundary_status"},
      {"derivation_reasons", {:fun, &pressure_reasons/1}},
      {"feedback_source", {:env, :source_path}},
      {"feedback_scope", {:const, "resource_filter"}},
      {"trust_boundary",
       BranchRows.trust_boundary([
         ["resource_trust_boundary"],
         ["resource_provenance", "trust_boundary"],
         ["source_resource_summary", "resource_trust_boundary"],
         ["source_resource_summary", "provenance", "trust_boundary"]
       ])}
    ]
  end

  defp availability_spec(field) do
    %{
      computed:
        base_computed("resource_availability_constraint", field) ++
          [{"available", {:const, false}}],
      passthrough:
        ~w(approval_status policy_classification resource_filter_status suppression_status required_operator_action)
    }
  end

  defp margin_spec(field) do
    %{
      computed:
        base_computed("resource_margin_pressure", field) ++
          [
            {field, {:env, :margin}},
            {"#{field}_threshold", {:fun, &threshold(&1, field)}}
          ]
    }
  end

  defp margin_value(row, field) do
    [
      row[field],
      get_in(row, ["source_resource_summary", field]),
      get_in(row, ["resource_summary", field])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil/1)
    |> Enum.find(&is_number/1)
  end

  defp threshold(row, field) do
    names = Map.fetch!(@thresholds, field)
    policy = fn name -> get_in(row, ["_source_report_policy", name]) end

    ScalarValues.numeric_or_nil(
      Enum.find_value(names, &row[&1]) || Enum.find_value(names, policy) ||
        row[field <> "_threshold"]
    )
  end

  defp pressure_reasons(row) do
    ["resource_filter_suppressed", row["suppressed_reason"]]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
  end
end
