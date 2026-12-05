defmodule OrbitalDynamics.CampaignEvidence.Families.ResourceProjection.Branches do
  @moduledoc """
  The branches stage of the resource projection family: a derived branch per spacecraft whose
  projection shows a storage overflow, downlink shortfall, battery overuse, thermal margin below
  limit, an unavailable resource or an activity type the resources rule out.

  The branch shape, its disambiguation and the event fields are declared
  (`Orbital.Lineage.Branch`, `Orbital.Lineage.Rows`). Which projection row is the pressure of a
  reason and how its flows, stations and sources are found stays here.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.{Branch, Rows}
  alias OrbitalDynamics.CampaignEvidence.Families.BranchRows

  alias OrbitalDynamics.CampaignPlanner.{
    ResourceProjectionRisk,
    ScalarValues,
    ScoreTermIdentifiers
  }

  @unavailability ~w(spacecraft_unavailable payload_unavailable spacecraft_degraded_payload_unavailable
                     activity_type_suppressed_by_resource_summary
                     activity_type_incompatible_with_resource_summary antenna_unavailable)

  # The projection pressure of a reason, and the flow field whose positive values select its rows.
  @flows %{
    "projected_storage_overflow" => {"storage_overflow", "storage_overflow_mb"},
    "projected_downlink_shortfall" => {"downlink_shortfall", "downlink_shortfall_mb"},
    "projected_battery_depletion" => {"battery_depletion", "battery_overuse_wh"}
  }

  @station_keys ["ground_station_id", "station_id", "id"]

  @doc "The branch declaration (see `Orbital.Lineage.Branch`)."
  def branch_declaration do
    %{
      id: {"derived_projected_resource_pressure_", [{:fun, &spacecraft_id/1}]},
      label: {"Derived projected resource pressure ", {:fun, &spacecraft_id/1}},
      metadata: [
        {"resource_projection_source_quality", "resource_source_quality"},
        {"resource_projection_trust_boundary_status", "resource_trust_boundary_status"}
      ],
      disambiguation: %{
        only_prefix: "derived_projected_resource_pressure_",
        base_key: "resource_projection_branch_base_id",
        identity_key: "resource_projection_branch_identity",
        identity:
          {:join,
           ~w(source_window_id source_window_ids source_activity_id source_activity_ids downlink_completion_source downlink_completion_sources downlink_demand_source downlink_demand_sources)},
        duplicate_pass: true
      }
    }
  end

  @doc "The branches of the collected reports (`[{report, path}]`)."
  def from_reports(entries, policy) do
    Enum.flat_map(entries, fn {report, source_path} ->
      marks = %{"_source_report_trust_boundary" => BranchRows.report_trust_boundary(report)}

      report
      |> Map.get("projected_resources", [])
      |> Enum.map(&Map.merge(Encoding.encode_value(&1), marks))
      |> Enum.flat_map(&build(&1, source_path, policy))
    end)
  end

  @doc "The branches (none or one) of a projection row found at `source_path`."
  def build(row, source_path, policy) do
    if spacecraft_id(row) in [nil, ""] do
      []
    else
      Branch.build(
        branch_declaration(),
        row,
        pressure_events(row, source_path, policy),
        source_path
      )
    end
  end

  @doc "Gives branches that share an id distinct ids."
  def disambiguate(branches), do: Branch.disambiguate(branches, branch_declaration())

  defp spacecraft_id(row), do: Map.get(row, "spacecraft_id") || Map.get(row, "scenario_id")
  defp scenario_id(row), do: Map.get(row, "scenario_id") || Map.get(row, "spacecraft_id")

  ## Events

  defp pressure_events(row, source_path, policy) do
    types = row |> Map.get("resource_pressure_types", []) |> List.wrap()

    List.flatten([
      overage(
        row,
        source_path,
        "projected_storage_overflow",
        "projected_storage_overflow_mb",
        [{"storage_margin", policy["storage_margin_threshold"]}],
        true
      ),
      overage(
        row,
        source_path,
        "projected_downlink_shortfall",
        "projected_downlink_shortfall_mb",
        [{"downlink_margin", policy["downlink_margin_threshold"]}],
        true
      ),
      overage(
        row,
        source_path,
        "projected_battery_depletion",
        "projected_battery_overuse_wh",
        [{"power_margin", policy["power_margin_threshold"]}],
        false
      ),
      thermal(row, source_path, types),
      for(
        type <- types,
        type in ResourceProjectionRisk.boolean_availability_pressure_types(),
        do: availability_event(row, source_path, type)
      ),
      for(
        type <- types,
        type in ResourceProjectionRisk.activity_type_constraint_pressure_types(),
        do: constraint_event(row, source_path, type)
      )
    ])
  end

  # A positive projected `field` is a downlink gap (when `gap?`) and a margin pressure.
  defp overage(row, source_path, reason, field, [{margin, threshold}], gap?) do
    case ScalarValues.numeric_or_nil(row[field]) do
      value when is_number(value) and value > 0.0 ->
        gap = if gap?, do: [event(row, source_path, reason, gap_spec(), %{gap: value})], else: []
        gap ++ [margin_event(row, source_path, reason, margin, threshold, %{field => value})]

      _value ->
        []
    end
  end

  defp thermal(row, source_path, types) do
    margin = ScalarValues.numeric_or_nil(row["thermal_margin_c"])
    reason = "projected_thermal_margin_below_limit"

    cond do
      is_number(margin) and margin < 0.0 ->
        [
          margin_event(row, source_path, reason, "thermal_margin_c", 0.0, %{
            "thermal_margin_c" => margin
          })
        ]

      "thermal_margin_below_limit" in types ->
        [margin_event(row, source_path, reason, "thermal_margin_c", 0.0, %{})]

      true ->
        []
    end
  end

  defp event(row, source_path, reason, spec, env) do
    Rows.build(
      spec,
      row,
      Map.merge(env, %{source_path: source_path, reason: reason, pressure: pressure(row, reason)})
    )
  end

  defp common do
    [
      {"feedback_source", {:env, :source_path}},
      {"feedback_scope", {:const, "resource_projection"}},
      {"trust_boundary",
       {:first,
        [
          "resource_trust_boundary",
          "trust_boundary",
          {:path, ["provenance", "trust_boundary"]},
          "_source_report_trust_boundary"
        ]}}
    ]
  end

  defp gap_spec do
    %{
      computed:
        [
          {"type", {:const, "downlink_completion_gap"}},
          {"scenario_id", {:fun, &scenario_id/1}},
          {"ground_station_id", {:env_fun, &ground_station_id/2}},
          {"required_contacts", {:const, 1}},
          {"planned_contacts", {:const, 0}},
          {"required_downlink_mb", {:env_fun, &required_downlink_mb/2}},
          {"planned_downlink_mb", {:env_fun, &planned_downlink_mb/2}},
          {"starts_at_s", {:const, 0.0}},
          {"ends_at_s", {:env_fun, &pressure_end_s/2}},
          {"source_activity_id",
           {:env_fun, fn _row, env -> stable_activity_id(env.pressure) end}},
          {"source_activity_ids", {:env_fun, &pressure_activity_ids/2}},
          {"downlink_demand_sources", {:env_fun, &downlink_sources/2}},
          {"downlink_completion_sources", {:env_fun, &downlink_sources/2}},
          {"derivation_reasons", {:env_fun, fn _row, env -> [env.reason] end}}
        ] ++ common()
    }
  end

  defp margin_event(row, source_path, reason, field, threshold, extra) do
    spec = %{
      computed:
        [
          {"type", {:const, "resource_margin_pressure"}},
          {"spacecraft_id", {:fun, &spacecraft_id/1}},
          {"scenario_id", {:fun, &scenario_id/1}},
          {"resource_field", {:const, field}},
          {field, {:const, 0.0}},
          {"#{field}_threshold", {:const, threshold}},
          {"starts_at_s", {:const, 0.0}},
          {"ends_at_s", {:env_fun, &pressure_end_s/2}},
          {"source_activity_id",
           {:env_fun, fn _row, env -> stable_activity_id(env.pressure) end}},
          {"source_activity_ids", {:env_fun, &pressure_activity_ids/2}},
          {"derivation_reasons", {:env_fun, fn _row, env -> [env.reason] end}},
          {"source_quality", "resource_source_quality"}
        ] ++ common()
    }

    row |> event(source_path, reason, spec, %{}) |> Map.merge(extra) |> Encoding.compact_map()
  end

  defp availability_event(row, source_path, type) do
    field =
      case type do
        "spacecraft_unavailable" -> "spacecraft_available"
        "antenna_unavailable" -> "antenna_available"
        _type -> "payload_available"
      end

    spec = %{
      computed:
        [
          {"type", {:const, "resource_availability_constraint"}},
          {"spacecraft_id", {:fun, &scenario_id/1}},
          {"resource_field", {:const, field}},
          {"available", {:const, false}},
          {field, {:const, false}},
          {"degraded", {:const, if(type == "spacecraft_degraded_payload_unavailable", do: true)}}
        ] ++ activity_fields(type)
    }

    event(row, source_path, type, spec, %{})
  end

  defp constraint_event(row, source_path, type) do
    spec = %{
      computed:
        [
          {"type", {:const, "degraded_spacecraft"}},
          {"scenario_id", {:fun, &scenario_id/1}},
          {"spacecraft_id", {:fun, &scenario_id/1}},
          {"mode", {:const, "resource_activity_type_constraint"}},
          {"incompatible_activity_types",
           {:env_fun, &ResourceProjectionRisk.activity_constraint_types(&1, &2.pressure)}}
        ] ++ activity_fields(type)
    }

    event(row, source_path, type, spec, %{})
  end

  defp activity_fields(type) do
    [
      {"source_quality", "resource_source_quality"},
      {"source_activity_id",
       {:env_fun,
        fn row, env -> stable_activity_id(env.pressure) || List.first(row_activity_ids(row)) end}},
      {"source_activity_ids",
       {:env_fun,
        fn row, env ->
          pressure_activity_ids(row, env) ||
            case row_activity_ids(row) do
              [] -> nil
              ids -> ids
            end
        end}},
      {"derivation_reasons", {:const, ["projected_#{type}"]}}
    ] ++ common()
  end

  ## Row facts

  defp pressure(row, reason) do
    cond do
      match?({_pressure, _field}, @flows[reason]) ->
        ResourceProjectionRisk.first_pressure([row], elem(@flows[reason], 0))

      reason in @unavailability ->
        ResourceProjectionRisk.first_pressure([row], reason)

      true ->
        %{}
    end
  end

  defp pressure_flow_rows(row, %{reason: reason}) do
    case @flows[reason] do
      {_pressure, field} ->
        Enum.filter(
          ResourceProjectionRisk.flow_rows(row),
          &ScalarValues.positive_number?(&1[field])
        )

      nil when reason in @unavailability ->
        Enum.filter(
          ResourceProjectionRisk.flow_rows(row),
          &(&1["resource_effect_reason"] == reason)
        )

      nil ->
        []
    end
  end

  defp pressure_activity_ids(row, env) do
    row
    |> pressure_flow_rows(env)
    |> Enum.map(&Map.get(&1, "activity_id"))
    |> stable_ids()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  defp stable_ids(values),
    do: values |> Enum.filter(&ScalarValues.stable_id_string?/1) |> Enum.uniq() |> Enum.sort()

  defp stable_activity_id(%{"activity_id" => id}),
    do: if(ScalarValues.stable_id_string?(id), do: id)

  defp stable_activity_id(_pressure), do: nil

  defp row_activity_ids(row) do
    ~w(source_activity_ids source_activity_id activity_ids activity_id source_activity source_activities)
    |> Enum.flat_map(&List.wrap(row[&1]))
    |> Enum.map(fn
      %{} = activity -> Map.get(activity, "activity_id") || Map.get(activity, "id")
      value -> value
    end)
    |> stable_ids()
  end

  defp pressure_end_s(row, %{pressure: pressure}) do
    Enum.find(
      [
        Map.get(pressure, "ends_at_s"),
        Map.get(pressure, "starts_at_s"),
        Map.get(row, "ends_at_s")
      ],
      &is_number/1
    )
  end

  defp ground_station_id(row, %{pressure: pressure}) do
    entity = fn owner, key -> ScoreTermIdentifiers.entity_id(owner[key], @station_keys) end

    Enum.find(
      [
        pressure["ground_station_id"],
        pressure["station_id"],
        entity.(pressure, "ground_station"),
        entity.(pressure, "station"),
        row["ground_station_id"],
        row["station_id"],
        entity.(row, "ground_station"),
        entity.(row, "station")
      ],
      &ScalarValues.stable_id_string?/1
    )
  end

  # The first number of `fields` on the pressure, the row, each with its throughput model and
  # activity context.
  defp first_number(row, pressure, fields) do
    for owner <- [pressure, row],
        path <- [[], ["throughput_model"], ["activity_context"]],
        field <- fields,
        do: get_in(owner, path ++ [field])
  end

  defp planned_downlink_mb(row, %{pressure: pressure}) do
    row
    |> first_number(pressure, ~w(planned_downlink_mb selected_downlink_mb actual_downlink_mb))
    |> Enum.map(&ScalarValues.numeric_or_nil/1)
    |> Enum.find(&is_number/1)
    |> case do
      value when is_number(value) -> max(value, 0.0)
      _value -> 0.0
    end
  end

  defp required_downlink_mb(row, %{pressure: pressure, gap: gap} = env) do
    row
    |> first_number(pressure, ~w(required_downlink_mb target_downlink_mb downlink_requirement_mb))
    |> Enum.map(&ScalarValues.numeric_or_nil/1)
    |> Enum.find(&is_number/1)
    |> case do
      value when is_number(value) -> max(value, 0.0)
      _value -> max(planned_downlink_mb(row, env) + gap, gap)
    end
  end

  defp downlink_sources(row, env) do
    fields =
      ~w(downlink_demand_source downlink_demand_sources downlink_completion_source downlink_completion_sources)

    flows =
      for flow <- pressure_flow_rows(row, env),
          path <- [[], ["throughput_model"], ["activity_context"]],
          field <- fields,
          do: get_in(flow, path ++ [field])

    explicit = BranchRows.sorted_values(Enum.map(fields, &row[&1]) ++ flows)

    case explicit do
      [] ->
        row
        |> pressure_activity_ids(env)
        |> List.wrap()
        |> Enum.map(&"resource_projection.#{env.reason}:#{&1}")
        |> Enum.uniq()
        |> Enum.sort()

      sources ->
        sources
    end
  end
end
