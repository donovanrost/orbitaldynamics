defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactContention.CountFields.CountMaps.RequiredOperatorActions do
  @moduledoc false

  # Keeps the review actions whose counts fit within the conflict group and invalid
  # contact input counts they review.
  def correlated_counts(conflict_group_count, invalid_contact_input_count, counts)
      when is_map(counts) do
    [
      {"review_contact_contention", conflict_group_count},
      {"review_invalid_contact_contention_input", invalid_contact_input_count}
    ]
    |> Enum.reduce(%{}, fn {action, expected_count}, correlated ->
      count = Map.get(counts, action)

      if is_integer(count) and count > 0 and is_number(expected_count) and expected_count > 0 and
           count <= expected_count do
        Map.put(correlated, action, count)
      else
        correlated
      end
    end)
    |> non_empty_counts()
  end

  def correlated_counts(_conflict_group_count, _invalid_contact_input_count, _counts), do: nil

  defp non_empty_counts(counts) when map_size(counts) == 0, do: nil
  defp non_empty_counts(counts), do: counts
end
