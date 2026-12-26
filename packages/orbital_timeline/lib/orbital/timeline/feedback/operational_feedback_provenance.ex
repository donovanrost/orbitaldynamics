defmodule Orbital.Timeline.Feedback.OperationalFeedbackProvenance do
  @moduledoc false

  alias Orbital.Timeline.Feedback.ArtifactValue

  def build(acc, operational_feedback, source_counts, schema_contract) do
    input_keys = operational_feedback_data_keys(operational_feedback)
    excluded_count = Map.get(source_counts, "source_operational_feedback_excluded_count", 0)

    if input_keys == [] and excluded_count == 0 do
      nil
    else
      trust_boundaries = Enum.sort(acc.boundaries)
      weighted_feedback_row_count = acc.weighted
      feedback_weight_sources = Enum.sort(acc.sources)
      source_quality_counts = acc.quality

      feedback_trust_boundaries =
        Map.take(acc.fields, input_keys)
        |> Map.new(fn {field, values} ->
          {field, Map.new(values, fn {k, v} -> {k, Enum.sort(v)} end)}
        end)

      source =
        source_counts
        |> Map.merge(%{
          "source" => "timeline_feedback_report.rows",
          "source_report_contract" => schema_contract,
          "source_report_count" => 1,
          "source_report_row_count" => acc.rows,
          "input_keys" => input_keys,
          "realized_activity_count" => acc.realized,
          "trust_boundary_status" => if(trust_boundaries == [], do: "missing", else: "declared"),
          "trust_boundaries" => trust_boundaries
        })
        |> ArtifactValue.maybe_put(
          "weighted_feedback_row_count",
          positive_integer_or_nil(weighted_feedback_row_count)
        )
        |> ArtifactValue.maybe_put(
          "feedback_weight_sources",
          if(feedback_weight_sources == [], do: nil, else: feedback_weight_sources)
        )
        |> ArtifactValue.maybe_put(
          "source_realized_source_quality_counts",
          if(map_size(source_quality_counts) == 0, do: nil, else: source_quality_counts)
        )
        |> ArtifactValue.maybe_put(
          "feedback_trust_boundaries",
          if(map_size(feedback_trust_boundaries) == 0, do: nil, else: feedback_trust_boundaries)
        )
        |> ArtifactValue.compact_map()

      %{
        "model" => "timeline_feedback_report_rows_to_operational_feedback",
        "merge_order" => ["timeline_feedback_report.rows"],
        "input_keys" => input_keys,
        "source_count" => 1,
        "sources" => [source],
        "explicit_request_override" => false
      }
    end
  end

  defp operational_feedback_data_keys(feedback) when is_map(feedback) do
    feedback
    |> Enum.filter(fn {_key, value} -> is_map(value) and map_size(value) > 0 end)
    |> Enum.map(fn {key, _value} -> key end)
    |> Enum.sort()
  end

  defp positive_integer_or_nil(value) when is_integer(value) and value > 0, do: value
  defp positive_integer_or_nil(_value), do: nil

  defp row_feedback_trust_boundaries(row) do
    context = Map.get(row, "realized_activity_context", %{})
    provenance = Map.get(row, "realized_provenance", %{})
    context_provenance = Map.get(context, "provenance", %{})

    [
      Map.get(row, "realized_trust_boundary"),
      Map.get(provenance, "trust_boundary"),
      Map.get(context, "trust_boundary"),
      Map.get(context_provenance, "trust_boundary")
    ]
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> Enum.sort()
  end

  def new,
    do: %{
      boundaries: MapSet.new(),
      sources: MapSet.new(),
      quality: %{},
      fields: %{},
      rows: 0,
      realized: 0,
      weighted: 0
    }

  def add(acc, row, {_, specs}) do
    boundaries = row_feedback_trust_boundaries(row)
    weighted = is_number(row["feedback_weight"]) and row["feedback_weight"] > 0
    source = row["feedback_weight_source"]
    quality = row["realized_source_quality"]

    n =
      if row["status"] in ["matched", "realized_only"],
        do: Map.get(row, "realized_match_count", 1),
        else: 0

    fields =
      if boundaries == [] do
        acc.fields
      else
        Enum.reduce(specs, acc.fields, fn {field, key_fun, value_fun}, fields ->
          key = ArtifactValue.stringify_scalar(key_fun.(row))

          if key in [nil, ""] or is_nil(value_fun.(row)) do
            fields
          else
            values = Map.get(fields, field, %{})

            merged =
              Enum.reduce(boundaries, Map.get(values, key, MapSet.new()), &MapSet.put(&2, &1))

            Map.put(fields, field, Map.put(values, key, merged))
          end
        end)
      end

    %{
      acc
      | rows: acc.rows + 1,
        realized: acc.realized + n,
        fields: fields,
        weighted: acc.weighted + if(weighted, do: 1, else: 0),
        boundaries: Enum.reduce(boundaries, acc.boundaries, &MapSet.put(&2, &1)),
        sources:
          if(weighted and source not in [nil, ""],
            do: MapSet.put(acc.sources, source),
            else: acc.sources
          ),
        quality:
          if(quality, do: Map.update(acc.quality, quality, 1, &(&1 + 1)), else: acc.quality)
    }
  end
end
