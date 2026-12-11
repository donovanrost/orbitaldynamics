defmodule Orbital.MissionAnalysis.VerificationEvidence do
  @moduledoc false
  alias Orbital.MissionAnalysis.ReportData

  def run(nil, _, plan), do: plan.(nil)
  def run(:compact_replay, _, plan), do: plan.(fn _, _, row -> row end)
  def run(:summary, _, plan), do: plan.(fn _, _, row -> brief(row) end)

  def run(sink, trials?, plan) when is_function(sink, 1) do
    if trials? do
      # Trial evaluation can revisit the same asset. Publish only the winner;
      # immutable references let the search retain or replace its incumbent.
      dir =
        Path.join(
          System.tmp_dir!(),
          "orbital-verification-" <> Base.url_encode64(:crypto.strong_rand_bytes(18))
        )

      File.mkdir!(dir)

      try do
        save = fn _, _, row ->
          key = Integer.to_string(System.unique_integer([:positive]))

          File.write!(Path.join(dir, key), :erlang.term_to_binary(ReportData.encode(row)), [
            :exclusive
          ])

          Map.put(brief(row), "trial_evidence_key", key)
        end

        with {:ok, report, timings} <- plan.(save) do
          attitude =
            Enum.reduce(
              ["horizon_coverage", "resource_feasibility"],
              report["attitude_planning"],
              fn part, att ->
                if is_map(att) and is_map(att[part]) do
                  update_in(att, [part, "assets"], fn assets ->
                    Map.new(Enum.sort(assets), fn {id, row} ->
                      file = Path.join(dir, Map.fetch!(row, "trial_evidence_key"))
                      emit(sink, part, id, :erlang.binary_to_term(File.read!(file), [:safe]))
                      {id, Map.delete(row, "trial_evidence_key")}
                    end)
                  end)
                else
                  att
                end
              end
            )

          {:ok, %{report | "attitude_planning" => attitude}, timings}
        end
      after
        File.rm_rf!(dir)
      end
    else
      plan.(fn part, id, row ->
        emit(sink, part, id, ReportData.encode(row))
        brief(row)
      end)
    end
  catch
    {:verification_sink_failed, _, _, _} = reason -> {:error, reason}
  end

  def run(_, _, _),
    do:
      {:error,
       {:invalid_mission_analysis, "verification_sink requires :summary or a batch callback"}}

  def retain(%{verification_capture: capture}, part, id, row) when is_function(capture, 3),
    do: capture.(part, id, row)

  def retain(_, _, _, row), do: row

  defp brief(row), do: %{"status" => Map.fetch!(row, "status"), "evidence_retention" => "summary"}

  defp emit(sink, part, id, row) do
    case sink.(%{"section" => part, "asset_id" => id, "evidence" => row}) do
      :ok -> :ok
      {:error, reason} -> throw({:verification_sink_failed, part, id, reason})
      _ -> throw({:verification_sink_failed, part, id, :invalid_acknowledgement})
    end
  end
end
