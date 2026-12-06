defmodule Orbital.Review.Families.Support.CandidateRefreshWalk do
  @moduledoc """
  The walk over a candidate refresh artifact that every operator review family repeats: read the
  family's reports from declared paths of the artifact (and of the artifact's embedded result
  artifacts) and hand each one to the family's row builder.

  A walk is declared as data:

    * `:stringify` - stringify the artifact's keys first;
    * `:direct` - key paths of the artifact that hold a report or a list of reports; each is
      labelled `"candidate_refresh.<path joined by .>"`;
    * `:result_contract` - the `schema_contract` of a result artifact that is itself a report of the
      family (or `nil`);
    * `:result_keys` - key paths read from a result artifact that is not.

  `row_fn` is `fn report_or_reports, source -> rows end`.
  """

  alias Orbital.Review.Families.Support.RowSupport

  @result_keys ["source_result_artifact", "result_artifact"]

  @doc "The rows of the families reports found in `artifact`."
  @spec rows(map(), map(), (term(), String.t() -> [map()])) :: [map()]
  def rows(artifact, walk, row_fn) do
    artifact = if walk.stringify, do: RowSupport.stringify_keys(artifact), else: artifact

    direct =
      Enum.flat_map(walk.direct, fn path ->
        row_fn.(get_in(artifact, path), "candidate_refresh." <> Enum.join(path, "."))
      end)

    direct ++
      Enum.flat_map(@result_keys, fn key ->
        result_rows(artifact[key], "candidate_refresh." <> key, walk, row_fn)
      end)
  end

  defp result_rows(artifacts, source, walk, row_fn) when is_list(artifacts) do
    artifacts
    |> Enum.with_index()
    |> Enum.flat_map(fn {artifact, index} ->
      result_rows(artifact, "#{source}[#{index}]", walk, row_fn)
    end)
  end

  defp result_rows(
         %{"schema_contract" => contract} = report,
         source,
         %{result_contract: contract},
         row_fn
       )
       when is_binary(contract),
       do: row_fn.(report, source)

  defp result_rows(%{} = artifact, source, walk, row_fn) do
    artifact = RowSupport.stringify_keys(artifact)

    Enum.flat_map(walk.result_keys, fn path ->
      row_fn.(get_in(artifact, path), "#{source}.#{Enum.join(path, ".")}")
    end)
  end

  defp result_rows(_artifact, _source, _walk, _row_fn), do: []
end
