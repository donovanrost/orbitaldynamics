defmodule Orbital.Timeline.Feedback.OperationalFeedbackSummary do
  @moduledoc false

  alias Orbital.Timeline.Feedback.{
    ArtifactValue,
    DownlinkDemandFeedback,
    ExecutionUncertainty,
    FeedbackAggregation,
    OperationalFeedbackProvenance,
    OutcomeValue,
    ResourceFeedback
  }

  @metrics ~w(contact_success_rate station_throughput_factor observation_success_rate
              image_quality_score cloud_cover_fraction blur_score target_priority_overrides
              maneuver_success_rate command_success_rate downlink_demand_mb downlink_demand_sources
              resource_margin_overrides resource_availability_overrides)

  defp target_priority_value(%{"feedback_kind" => "observation"} = row) do
    first_target_priority_number(row, [
      ["realized_activity_context", "target_priority"],
      ["source_activity_context", "target_priority"],
      "realized_target_priority",
      "target_priority"
    ])
  end

  defp target_priority_value(_row), do: nil

  defp maneuver_execution_uncertainty_feedback_entry(row) do
    %{
      "execution_uncertainty_status" => row["execution_uncertainty_status"],
      "execution_uncertainty" => row["execution_uncertainty"],
      "timing_3sigma_s" => ExecutionUncertainty.numeric_value(row["timing_3sigma_s"]),
      "delta_v_3sigma_km_s" => ExecutionUncertainty.numeric_triplet(row["delta_v_3sigma_km_s"]),
      "delta_v_3sigma_magnitude_km_s" =>
        ExecutionUncertainty.numeric_value(row["delta_v_3sigma_magnitude_km_s"]),
      "execution_uncertainty_source" => row["execution_uncertainty_source"]
    }
    |> ArtifactValue.compact_map()
    |> case do
      %{"execution_uncertainty_status" => status} = entry
      when status in ["declared", "missing"] ->
        entry

      _entry ->
        %{}
    end
  end

  defp first_target_priority_number(row, fields) do
    Enum.find_value(fields, fn field ->
      value =
        case field do
          path when is_list(path) -> get_in(row, path)
          field -> Map.get(row, field)
        end

      ExecutionUncertainty.numeric_value(value)
    end)
  end

  defp contact_success_value(%{"feedback_kind" => "contact"} = row, config) do
    OutcomeValue.contact_success(
      row,
      Map.fetch!(config, :realized_completion_statuses),
      Map.fetch!(config, :realized_failure_statuses)
    )
  end

  defp contact_success_value(_row, _config), do: nil

  defp station_throughput_value(%{"feedback_kind" => "contact"} = row) do
    OutcomeValue.station_throughput(row)
  end

  defp station_throughput_value(_row), do: nil

  defp observation_success_value(%{"feedback_kind" => "observation"} = row, config) do
    OutcomeValue.observation_success(
      row,
      Map.fetch!(config, :provider_result_map_value_keys),
      Map.fetch!(config, :realized_completion_statuses),
      Map.fetch!(config, :realized_failure_statuses)
    )
  end

  defp observation_success_value(_row, _config), do: nil

  defp image_quality_score_value(%{"feedback_kind" => "observation"} = row) do
    OutcomeValue.image_quality_score(row)
  end

  defp image_quality_score_value(_row), do: nil

  defp cloud_cover_value(%{"feedback_kind" => "observation"} = row) do
    OutcomeValue.cloud_cover(row)
  end

  defp cloud_cover_value(_row), do: nil

  defp blur_score_value(%{"feedback_kind" => "observation"} = row) do
    OutcomeValue.blur_score(row)
  end

  defp blur_score_value(_row), do: nil

  defp image_quality_status_value(%{"feedback_kind" => "observation"} = row) do
    OutcomeValue.image_quality_status(row)
  end

  defp image_quality_status_value(_row), do: nil

  defp image_quality_source_value(%{"feedback_kind" => "observation"} = row) do
    OutcomeValue.image_quality_source(row)
  end

  defp image_quality_source_value(_row), do: nil

  defp maneuver_success_value(%{"feedback_kind" => "maneuver"} = row, config) do
    OutcomeValue.maneuver_success(
      row,
      Map.fetch!(config, :realized_completion_statuses),
      Map.fetch!(config, :realized_failure_statuses)
    )
  end

  defp maneuver_success_value(_row, _config), do: nil

  defp command_success_value(%{"feedback_kind" => kind} = row, config)
       when kind in ["command", "health_check"] do
    OutcomeValue.command_success(
      row,
      Map.fetch!(config, :realized_completion_statuses),
      Map.fetch!(config, :realized_failure_statuses)
    )
  end

  defp command_success_value(_row, _config), do: nil

  @text ~w(image_quality_status image_quality_source)
  @extra @text ++ ["maneuver_execution_uncertainty"]

  def build(rows, config) do
    rows
    |> Enum.reduce(new(), fn row, acc ->
      row = ArtifactValue.stringify_keys(row)

      if FeedbackAggregation.excluded?(row),
        do: acc,
        else: add_included(acc, row, config, ResourceFeedback.spacecraft_id(row))
    end)
    |> finish()
  end

  def new, do: Map.from_keys(@extra ++ @metrics, %{})

  # With a trust boundary, each contribution feeds both accumulators.
  # Exclusions still attest kind-specific evidence, even at zero weight.
  def fold(summary, provenance, row, config, excluded?) do
    spacecraft = unless excluded?, do: ResourceFeedback.spacecraft_id(row)

    case OperationalFeedbackProvenance.add(provenance, row) do
      {updated, []} ->
        {if(excluded?, do: summary, else: add_included(summary, row, config, spacecraft)),
         updated}

      {updated, boundaries} when excluded? ->
        {nil, updated, _} = add_kind({nil, updated, boundaries}, row, 0, config)
        {summary, updated}

      {updated, boundaries} ->
        {summary, updated, _} =
          add_included({summary, updated, boundaries}, row, config, spacecraft)

        {summary, updated}
    end
  end

  defp add_included(acc, row, config, spacecraft) do
    weight = OutcomeValue.average_weight(row)
    acc = add_kind(acc, row, weight, config)

    acc =
      case spacecraft do
        nil ->
          acc

        key ->
          acc
          |> put(
            "resource_margin_overrides",
            key,
            ResourceFeedback.margin_trust_value(row),
            weight
          )
          |> put(
            "resource_availability_overrides",
            key,
            ResourceFeedback.availability_trust_value(row),
            weight
          )
      end

    acc =
      case DownlinkDemandFeedback.contribution(row, weight) do
        nil ->
          acc

        {key, mb, sources} ->
          acc
          |> put("downlink_demand_mb", key, mb, weight)
          |> put("downlink_demand_sources", key, sources, weight)
      end

    if row["execution_uncertainty_status"] in ["declared", "missing"] do
      put(
        acc,
        "maneuver_execution_uncertainty",
        row["activity_id"],
        maneuver_execution_uncertainty_feedback_entry(row),
        weight
      )
    else
      acc
    end
  end

  defp add_kind(acc, %{"feedback_kind" => "observation"} = row, w, config) do
    target = row["target_id"]
    key = ArtifactValue.stringify_scalar(target)

    acc
    |> put("observation_success_rate", key, observation_success_value(row, config), w)
    |> put("image_quality_score", key, image_quality_score_value(row), w)
    |> put("cloud_cover_fraction", key, cloud_cover_value(row), w)
    |> put("blur_score", key, blur_score_value(row), w)
    |> put("target_priority_overrides", key, target_priority_value(row), w)
    |> put("image_quality_status", target, image_quality_status_value(row), w)
    |> put("image_quality_source", target, image_quality_source_value(row), w)
  end

  defp add_kind(acc, %{"feedback_kind" => "contact"} = row, w, config) do
    key = ArtifactValue.stringify_scalar(row["ground_station_id"])

    acc
    |> put("contact_success_rate", key, contact_success_value(row, config), w)
    |> put("station_throughput_factor", key, station_throughput_value(row), w)
  end

  defp add_kind(acc, %{"feedback_kind" => "maneuver"} = row, w, config) do
    put(
      acc,
      "maneuver_success_rate",
      ArtifactValue.stringify_scalar(row["activity_id"]),
      maneuver_success_value(row, config),
      w
    )
  end

  defp add_kind(acc, %{"feedback_kind" => kind} = row, w, config)
       when kind in ["command", "health_check"] do
    put(
      acc,
      "command_success_rate",
      ArtifactValue.stringify_scalar(row["activity_id"]),
      command_success_value(row, config),
      w
    )
  end

  defp add_kind(acc, _, _, _), do: acc

  defp put(acc, _, key, value, _) when key in [nil, ""] or value in [nil, "", %{}, []], do: acc

  defp put({summary, provenance, boundaries}, field, key, value, w) do
    updated =
      if field in @extra,
        do: provenance,
        else: OperationalFeedbackProvenance.record(provenance, boundaries, field, key)

    {if(summary, do: put(summary, field, key, value, w)), updated, boundaries}
  end

  defp put(acc, field, key, value, w) do
    values = Map.fetch!(acc, field)
    old = Map.get(values, key)

    result =
      case field do
        "downlink_demand_sources" ->
          Enum.reduce(value, old || MapSet.new(), &MapSet.put(&2, &1))

        "downlink_demand_mb" ->
          sum(old || {0.0, 0.0}, value)

        "resource_margin_overrides" ->
          ResourceFeedback.merge_margin_feedback(old || %{}, value)

        "resource_availability_overrides" ->
          ResourceFeedback.merge_availability_feedback(old || %{}, value)

        "maneuver_execution_uncertainty" ->
          value

        f when f in @text ->
          if(old, do: min(old, value), else: value)

        _ when is_number(value) and w > 0 ->
          v = if field == "target_priority_overrides", do: max(value, 0.0), else: value
          {total, weights} = old || {{0.0, 0.0}, {0.0, 0.0}}
          {sum(total, v * w), sum(weights, w)}

        _ ->
          nil
      end

    if result, do: Map.put(acc, field, Map.put(values, key, result)), else: acc
  end

  # Neumaier compensation also handles a new term larger than the running sum.
  defp sum({s, c}, x) do
    t = s + x
    e = if abs(s) >= abs(x), do: s - t + x, else: x - t + s
    {t, c + e}
  end

  def finish(acc) do
    Map.new(acc, fn {field, values} ->
      {field, Map.new(values, fn {k, v} -> {k, final(field, v)} end)}
    end)
  end

  defp final(_, %MapSet{} = values), do: Enum.sort(values)

  defp final(field, {{s, c}, {w, d}}) do
    avg = (s + c) / (w + d)
    if field == "target_priority_overrides", do: avg, else: max(0.0, min(1.0, avg))
  end

  defp final(_, {s, c}), do: s + c
  defp final(_, v), do: v
end
