defmodule Orbital.MissionAnalysis.WindowEvidence do
  @moduledoc """
  Evidence links for shared-demand reports. The digest covers the complete
  projected source window, including sample counts and endpoint checks.
  """
  alias Orbital.Artifact.Encoding
  alias Orbital.MissionAnalysis.{ReportData, Scheduling.SharedDemand}

  def scheme, do: "sha256:orbital-canonical-json-v1"
  def digest(window), do: Encoding.content_digest(ReportData.encode(window))

  @doc false
  def dispositions(decisions, activities, ledger?) do
    index =
      Enum.reduce(decisions, %{}, fn d, index ->
        status =
          if SharedDemand.proposed?(d, ledger?), do: "proposed", else: "shortlisted_refused"

        put(index, d, status)
      end)

    Enum.reduce(activities, index, &put(&2, &1, "booked"))
  end

  defp put(index, row, status) do
    id = Map.fetch!(row, "opportunity_id")
    Map.update(index, row["asset_id"], %{id => status}, &Map.put(&1, id, status))
  end

  @doc false
  def summary(row, statuses) do
    {window, row} = Map.pop!(ReportData.encode(row), "window_evidence")
    disposition = Map.get(statuses, row["id"], "outside_route")

    summary =
      Map.merge(row, %{
        "entry_margin_s" => Map.fetch!(window, "entry_margin_s"),
        "exit_margin_s" => Map.fetch!(window, "exit_margin_s"),
        "disposition" => disposition,
        "evidence_sha256" => Encoding.content_digest(window)
      })

    if disposition in ["proposed", "booked"],
      do: Map.put(summary, "window_evidence", window),
      else: summary
  end

  @doc false
  def validate!(%{"disposition" => status, "evidence_sha256" => hash} = row)
      when status in ["proposed", "booked", "shortlisted_refused", "outside_route"] and
             is_binary(hash) and byte_size(hash) == 64 do
    valid =
      case Map.fetch(row, "window_evidence") do
        {:ok, window} when is_map(window) ->
          status in ["proposed", "booked"] and Encoding.content_digest(window) == hash

        :error ->
          status in ["shortlisted_refused", "outside_route"] and
            match?({:ok, _}, Base.decode16(hash, case: :lower))

        _ ->
          false
      end

    unless valid, do: raise(ArgumentError, "invalid window evidence link")
    row
  end

  def validate!(_), do: raise(ArgumentError, "invalid window evidence summary")

  @doc false
  def resolve(%{"window_evidence" => window}), do: window
  def resolve(%{"evidence_sha256" => hash}), do: %{"evidence_sha256" => hash, "on_demand" => true}
  def resolve(_), do: :null

  @doc false
  def verify!(store, summaries) do
    wanted = Map.new(summaries, &{Map.fetch!(&1, "id"), &1})
    if map_size(wanted) != length(summaries), do: raise(ArgumentError, "duplicate opportunity id")

    found =
      store
      |> Orbital.MissionAnalysis.OpportunityPartitions.rows()
      |> Enum.reduce(%{}, fn row, found ->
        id = row["id"]

        case wanted[id] do
          nil ->
            found

          expected ->
            window = ReportData.encode(Map.fetch!(row, "window_evidence"))

            unless expected["asset_id"] == row["asset_id"] and
                     expected["request_id"] == row["request_id"] and
                     expected["starts_at_s"] == row["starts_at_s"] and
                     expected["ends_at_s"] == row["ends_at_s"] and
                     Encoding.content_digest(window) == expected["evidence_sha256"],
                   do: raise(ArgumentError, "window evidence mismatch for #{id}")

            Map.put(found, id, window)
        end
      end)

    if map_size(found) != map_size(wanted),
      do: raise(ArgumentError, "missing replayed opportunity")

    found
  end
end
