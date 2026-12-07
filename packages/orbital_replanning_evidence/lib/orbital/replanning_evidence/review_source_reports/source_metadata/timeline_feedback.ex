defmodule Orbital.ReplanningEvidence.ReviewSourceReports.SourceMetadata.TimelineFeedback do
  @moduledoc false

  alias Orbital.Artifact.Encoding
  alias Orbital.CampaignEvidence.Feedback.Normalization
  alias Orbital.CampaignEvidence.Feedback.TrustBoundaries

  alias Orbital.{
    ReplanningEvidence.OperationalFeedbackSourceMetadata,
    CampaignEvidence.ScalarValues
  }

  def source_metadata(reports_with_sources) do
    {reports, source_paths} = reports_and_source_paths(reports_with_sources)

    case reports do
      [] ->
        %{}

      [report] ->
        report
        |> source_report_metadata()
        |> put_if_present("source_report_paths", source_paths)
        |> put_if_absent(
          "trust_boundary_status",
          report_trust_boundary_status(reports)
        )
        |> put_if_absent("trust_boundaries", report_trust_boundaries(reports))
        |> put_if_absent(
          "feedback_trust_boundaries",
          reports_feedback_trust_boundaries(reports)
        )

      _reports ->
        %{
          "source_report_contract" => "timeline_feedback_report.v2",
          "source_report_count" => length(reports),
          "source_report_paths" => source_paths,
          "source_report_row_count" =>
            reports
            |> Enum.map(&report_row_count/1)
            |> Enum.sum(),
          "source_report_status_counts" => merge_report_count_maps(reports, "status_counts"),
          "source_feedback_kind_counts" =>
            merge_report_count_maps(reports, "feedback_kind_counts"),
          "source_match_strategy_counts" =>
            merge_report_count_maps(reports, "match_strategy_counts"),
          "source_scheduler_handoff_status_counts" =>
            merge_report_count_maps(reports, "scheduler_handoff_status_counts"),
          "source_planned_protection_decision_counts" =>
            merge_report_count_maps(reports, "planned_protection_decision_counts"),
          "trust_boundary_status" => report_trust_boundary_status(reports),
          "trust_boundaries" => report_trust_boundaries(reports),
          "feedback_trust_boundaries" => reports_feedback_trust_boundaries(reports)
        }
        |> Encoding.compact_map()
    end
  end

  def report_row_count(report) do
    Map.get(report, "row_count") || length(Map.get(report, "rows", []))
  end

  defp reports_and_source_paths(reports_with_sources) do
    reports = Enum.map(reports_with_sources, fn {_source_path, report} -> report end)
    source_paths = Enum.map(reports_with_sources, fn {source_path, _report} -> source_path end)

    {reports, source_paths}
  end

  defp merge_report_count_maps(reports, field) do
    reports
    |> Enum.map(&Map.get(&1, field))
    |> Enum.filter(&is_map/1)
    |> Enum.reduce(%{}, fn counts, merged ->
      counts
      |> Encoding.stringify_keys()
      |> Enum.reduce(merged, fn {key, value}, merged ->
        case ScalarValues.numeric_or_nil(value) do
          number when is_number(number) ->
            Map.update(merged, key, number, &(&1 + number))

          _value ->
            merged
        end
      end)
    end)
    |> case do
      counts when counts == %{} -> nil
      counts -> counts
    end
  end

  defp source_report_metadata(%{} = report) when map_size(report) > 0 do
    Encoding.compact_map(%{
      "source_report_contract" => Map.get(report, "schema_contract"),
      "source_report_count" => 1,
      "source_report_row_count" =>
        Map.get(report, "row_count") || length(Map.get(report, "rows", [])),
      "source_report_status_counts" => Map.get(report, "status_counts"),
      "source_feedback_kind_counts" => Map.get(report, "feedback_kind_counts"),
      "source_match_strategy_counts" => Map.get(report, "match_strategy_counts"),
      "source_scheduler_handoff_status_counts" =>
        Map.get(report, "scheduler_handoff_status_counts"),
      "source_planned_protection_decision_counts" =>
        Map.get(report, "planned_protection_decision_counts"),
      "source_operational_feedback_provenance" =>
        source_report_operational_feedback_provenance(report),
      "trust_boundary_status" => source_report_operational_feedback_trust_status(report),
      "trust_boundaries" => source_report_operational_feedback_trust_boundaries(report)
    })
  end

  defp source_report_metadata(_report), do: %{}

  defp source_report_operational_feedback_provenance(%{
         "operational_feedback_provenance" => %{} = provenance
       }),
       do: provenance

  defp source_report_operational_feedback_provenance(_report), do: nil

  defp source_report_operational_feedback_trust_status(report) do
    case source_report_operational_feedback_trust_boundaries(report) do
      boundaries when is_list(boundaries) and boundaries != [] -> "declared"
      _boundaries -> nil
    end
  end

  defp source_report_operational_feedback_trust_boundaries(report) do
    case source_report_operational_feedback_provenance(report) do
      %{} = provenance ->
        case TrustBoundaries.provenance_boundaries(provenance) do
          [] -> nil
          boundaries -> boundaries
        end

      _provenance ->
        nil
    end
  end

  defp report_trust_boundary_status(reports) do
    case report_trust_boundaries(reports) do
      boundaries when is_list(boundaries) and boundaries != [] -> "declared"
      _boundaries -> nil
    end
  end

  defp report_trust_boundaries(reports) do
    reports
    |> Enum.flat_map(fn report ->
      [
        Map.get(report, "trust_boundary"),
        get_in(report, ["provenance", "trust_boundary"]),
        source_report_operational_feedback_trust_boundaries(report)
      ]
    end)
    |> List.flatten()
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      boundaries -> boundaries
    end
  end

  defp reports_feedback_trust_boundaries(reports) do
    reports
    |> Enum.reduce(%{}, fn report, boundaries ->
      report_boundaries =
        case source_report_operational_feedback_trust_boundaries(report) do
          values when is_list(values) and values != [] ->
            %{
              "source_operational_feedback_provenance" =>
                source_report_operational_feedback_provenance(report)
            }
            |> source_feedback_trust_boundaries()
            |> TrustBoundaries.merge_maps()

          _values ->
            report_feedback_trust_boundaries(report)
        end

      TrustBoundaries.merge_maps([boundaries, report_boundaries])
    end)
    |> case do
      boundaries when boundaries == %{} -> nil
      boundaries -> boundaries
    end
  end

  defp report_feedback_trust_boundaries(report) do
    trust_boundary =
      Map.get(report, "trust_boundary") || get_in(report, ["provenance", "trust_boundary"])

    if trust_boundary in [nil, ""] do
      %{}
    else
      report
      |> Map.get("operational_feedback", %{})
      |> Normalization.normalize()
      |> Enum.reduce(%{}, fn {field, values}, boundaries ->
        values
        |> Enum.reduce(boundaries, fn {key, value}, boundaries ->
          if OperationalFeedbackSourceMetadata.value_present?(%{key => value}) do
            TrustBoundaries.put_boundary(boundaries, field, key, [trust_boundary])
          else
            boundaries
          end
        end)
      end)
    end
  end

  defp source_feedback_trust_boundaries(source) do
    direct =
      case Map.get(source, "feedback_trust_boundaries") do
        %{} = boundaries -> [boundaries]
        _boundaries -> []
      end

    provenance =
      source
      |> Map.get("source_operational_feedback_provenance", %{})
      |> Encoding.stringify_keys()

    provenance_direct =
      case Map.get(provenance, "feedback_trust_boundaries") do
        %{} = boundaries -> [boundaries]
        _boundaries -> []
      end

    nested =
      provenance
      |> Map.get("sources", [])
      |> Enum.flat_map(fn nested_source ->
        case nested_source
             |> Encoding.stringify_keys()
             |> Map.get("feedback_trust_boundaries") do
          %{} = boundaries -> [boundaries]
          _boundaries -> []
        end
      end)

    direct ++ provenance_direct ++ nested
  end

  defp put_if_present(map, _key, value) when value in [nil, []], do: map

  defp put_if_present(map, key, value), do: Map.put(map, key, value)

  defp put_if_absent(map, key, value) do
    if Map.has_key?(map, key) do
      map
    else
      put_if_present(map, key, value)
    end
  end
end
