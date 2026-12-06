defmodule OrbitalDynamics.CandidateRefresh.OperationalFeedback.RealizedActivityRows do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Feedback.Validation
  alias Orbital.Artifact.Encoding
  alias Orbital.Timeline.Feedback, as: TimelineFeedback
  alias OrbitalDynamics.CampaignEvidence.ReviewServices

  def sanitize_realized_activity_rows(rows) do
    Enum.map(rows, &sanitize_realized_activity_row/1)
  end

  def sanitize_realized_activity_row(%{} = row) do
    row = Encoding.stringify_keys(row)

    Validation.realized_unit_interval_paths()
    |> Enum.reduce(row, fn path, sanitized ->
      case Validation.unit_interval_status(get_in(sanitized, path)) do
        {:invalid_number, _number} -> delete_feedback_path(sanitized, path)
        {:invalid_shape, _shape} -> delete_feedback_path(sanitized, path)
        _status -> sanitized
      end
    end)
  end

  def sanitize_realized_activity_row(row), do: row

  def realized_activity_feedback(feedback, prior_candidates) when is_map(feedback) do
    case realized_activity_report(feedback, prior_candidates) do
      %{} = report -> TimelineFeedback.operational_feedback(report)
      _report -> %{}
    end
  end

  def realized_activity_feedback(_feedback, _prior_candidates), do: %{}

  def realized_activity_report(feedback, prior_candidates) when is_map(feedback) do
    case Map.get(feedback, "realized_activities") do
      rows when is_list(rows) and rows != [] ->
        realized_activity_report_for_rows(rows, prior_candidates)

      _rows ->
        nil
    end
  end

  def realized_activity_report(_feedback, _prior_candidates), do: nil

  def realized_activity_report_for_rows([], _prior_candidates), do: nil

  def realized_activity_report_for_rows(rows, prior_candidates) when is_list(rows) do
    realized_rows = sanitize_realized_activity_rows(rows)

    ReviewServices.timeline_feedback_report(prior_candidates, realized_rows)
  end

  def realized_activity_source(%{
        "operational_feedback_provenance" => %{"sources" => sources}
      })
      when is_list(sources) do
    Enum.find(sources, &(&1["source"] == "timeline_feedback_report.rows")) || %{}
  end

  def realized_activity_source(_report), do: %{}

  def put_source_realized_activity_summary(provenance, rows) when is_list(rows) do
    provenance
    |> maybe_put(
      "source_realized_activity_type_counts",
      realized_activity_source_counts(rows, &realized_activity_type/1)
    )
    |> maybe_put(
      "source_realized_direction_counts",
      realized_activity_source_counts(rows, &realized_activity_direction/1)
    )
    |> maybe_put(
      "source_realized_status_counts",
      realized_activity_source_counts(rows, &realized_activity_status/1)
    )
    |> maybe_put(
      "source_realized_feedback_weight_source_counts",
      realized_activity_source_counts(rows, &realized_activity_feedback_weight_source/1)
    )
    |> maybe_put(
      "source_realized_trust_boundary_status",
      source_realized_activity_trust_boundary_status(rows)
    )
    |> maybe_put(
      "source_realized_trust_boundaries",
      source_realized_activity_trust_boundaries(rows)
    )
  end

  def put_source_realized_activity_summary(provenance, _rows), do: provenance

  defp realized_activity_source_counts(rows, value_fun) do
    rows
    |> Enum.map(value_fun)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> non_empty_map()
  end

  defp realized_activity_type(row) do
    row
    |> Encoding.stringify_keys()
    |> Map.get("type")
    |> Encoding.encode_value()
  end

  defp realized_activity_direction(row) do
    row
    |> Encoding.stringify_keys()
    |> Map.get("direction")
    |> Encoding.encode_value()
  end

  defp realized_activity_status(row) do
    row
    |> Encoding.stringify_keys()
    |> Map.get("status")
    |> Encoding.encode_value()
  end

  defp realized_activity_feedback_weight_source(row) do
    row = Encoding.stringify_keys(row)

    Enum.find_value(
      [
        "feedback_weight_source",
        "feedback_sample_weight_source",
        "sample_weight_source",
        "confidence_weight_source"
      ],
      &Map.get(row, &1)
    )
    |> Encoding.encode_value()
  end

  defp source_realized_activity_trust_boundary_status(rows) do
    if source_realized_activity_trust_boundaries(rows) == [] do
      "missing"
    else
      "declared"
    end
  end

  defp source_realized_activity_trust_boundaries(rows) do
    rows
    |> Enum.flat_map(fn row ->
      row = Encoding.stringify_keys(row)

      [
        Map.get(row, "trust_boundary"),
        Map.get(row, "_source_report_trust_boundary"),
        get_in(row, ["provenance", "trust_boundary"]),
        get_in(row, ["metadata", "trust_boundary"])
      ]
    end)
    |> normalize_trust_boundaries()
  end

  defp delete_feedback_path(row, [field]), do: Map.delete(row, field)

  defp delete_feedback_path(row, [section, field]) do
    case Map.get(row, section) do
      %{} = section_map ->
        section_map = Map.delete(section_map, field)

        if map_size(section_map) == 0 do
          Map.delete(row, section)
        else
          Map.put(row, section, section_map)
        end

      _section ->
        row
    end
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  defp normalize_trust_boundaries(values) do
    values
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
