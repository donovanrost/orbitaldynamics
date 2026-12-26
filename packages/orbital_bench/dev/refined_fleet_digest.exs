defmodule RefinedFleetDigest do
  @moduledoc false

  # Sample counts describe work actually performed. Keep every other field
  # of the opportunities, bookings, decisions, requests and resource balances.
  def plan(report) do
    tables = ~w(requests opportunities activities selection_decisions remaining_resource_budgets)

    Enum.reduce(
      tables,
      :crypto.hash_update(:crypto.hash_init(:sha256), [
        "orbital.term.v1\0",
        <<?l, length(tables)::64>>
      ]),
      fn key, acc ->
        rows = Map.fetch!(report, key)
        rows = if is_map(rows), do: Enum.sort(rows), else: rows

        acc =
          :crypto.hash_update(acc, [
            <<?t, 2::64>>,
            Orbital.Artifact.CanonicalTerm.encode!(key),
            <<?l, length(rows)::64>>
          ])

        Enum.reduce(rows, acc, fn row, acc ->
          row =
            case key do
              "opportunities" ->
                row |> Map.delete("sample_count") |> without_evidence_count("window_evidence")

              k when k in ["activities", "selection_decisions"] ->
                without_evidence_count(row, "opportunity_evidence")

              _ ->
                row
            end

          :crypto.hash_update(acc, Orbital.Artifact.CanonicalTerm.encode!(row))
        end)
      end
    )
    |> :crypto.hash_final()
    |> Base.encode16(case: :lower)
  end

  defp without_evidence_count(row, key) do
    case row[key] do
      value when is_map(value) -> Map.put(row, key, Map.delete(value, "sample_count"))
      _ -> row
    end
  end

  def physics(report), do: Orbital.Artifact.CanonicalTerm.stream_digest!(report)
end
