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
  def resolve(%{"window_evidence" => window}), do: window
  def resolve(%{"evidence_sha256" => hash}), do: %{"evidence_sha256" => hash, "on_demand" => true}
  def resolve(_), do: :null
end
