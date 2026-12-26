defmodule Orbital.Campaign.FeedbackInput do
  @moduledoc """
  Fold a delivery of realized_activity.v2 JSON Lines into timeline feedback.

  The zero-argument source returns a fresh enumerable of binary chunks on each
  call, for example `fn -> File.stream!(path, 65_536) end`. Both passes must
  return the same lines. The first checks the contract and the supplied pinned
  manifest. The second emits each reconciled group at its last line, followed by
  unmatched planned rows in id order. Use a pure sink, since a source change
  can invalidate earlier callbacks. Only a successful result contains the
  accumulator. Memory includes the plan, line digests, key index, unfinished
  duplicate groups and the requested summary and sink output.
  """
  alias Orbital.Activity.RealizedActivitySpec
  alias Orbital.Timeline.Feedback

  def reduce(planned, manifest, reopen, initial, sink, opts \\ []) do
    index = manifest_index(manifest)

    source = fn pass, revision ->
      if manifest["plan_revision"] != revision, do: fail(1, "/plan_revision", :stale_plan)

      reopen.()
      |> lines()
      |> Stream.with_index(1)
      |> Stream.map(fn {bytes, i} ->
        row =
          case JSON.decode(bytes) do
            {:ok, row} -> row
            _ -> fail(i, "", :invalid_json)
          end

        if pass == :index, do: validate(row, i, manifest, index)
        {row, :crypto.hash(:sha256, bytes)}
      end)
    end

    {summary, result} =
      Feedback.reduce(planned, source, initial, sink, Keyword.put(opts, :pin_plan, true))

    {:ok, summary, result}
  rescue
    e in File.Error ->
      {:error, %{line: 1, pointer: "", reason: e.reason, message: Exception.message(e)}}
  catch
    {:invalid_feedback, e} ->
      {:error, e}

    {:changed_feedback_source, i} ->
      {:error,
       %{
         line: i,
         pointer: "",
         reason: :source_changed,
         message: "feedback source changed between passes"
       }}
  end

  defp manifest_index(%{"schema_contract" => "scheduler_handoff_manifest.v2", "rows" => rows})
       when is_list(rows) do
    Enum.reduce(rows, %{}, fn
      %{"id" => id} = row, index ->
        if Map.has_key?(index, id), do: fail(1, "/handoff_row_id", :ambiguous_handoff_row)
        Map.put(index, id, row["activity_id"])

      _, _ ->
        fail(1, "/handoff_row_id", :invalid_handoff_row)
    end)
  end

  defp manifest_index(_), do: fail(1, "/manifest_id", :invalid_manifest)

  defp validate(row, i, manifest, index) do
    case RealizedActivitySpec.issues(row) do
      [] ->
        :ok

      [%{"message" => message} = issue | _] ->
        pointer = Orbital.Artifact.Spec.issue_pointer(issue, row)
        fail(i, pointer, :invalid_activity, message)
    end

    if row["manifest_id"] do
      cond do
        row["manifest_id"] != manifest["manifest_id"] ->
          fail(i, "/manifest_id", :manifest_mismatch)

        row["plan_revision"] != manifest["plan_revision"] ->
          fail(i, "/plan_revision", :revision_mismatch)

        not Map.has_key?(index, row["handoff_row_id"]) ->
          fail(i, "/handoff_row_id", :unknown_handoff_row)

        index[row["handoff_row_id"]] != row["planned_activity_id"] ->
          fail(i, "/planned_activity_id", :activity_mismatch)

        true ->
          :ok
      end
    end
  end

  defp fail(i, pointer, reason, message \\ nil),
    do:
      throw(
        {:invalid_feedback,
         %{line: i, pointer: pointer, reason: reason, message: message || Atom.to_string(reason)}}
      )

  # Keep fragments in reverse order until the newline, even for tiny chunks.
  defp lines(chunks) do
    Stream.transform(
      chunks,
      fn -> [] end,
      fn bytes, parts ->
        split(:binary.split(bytes, "\n", [:global]), parts, [])
      end,
      fn
        [] -> {[], []}
        parts -> {[join(parts)], []}
      end,
      fn _ -> :ok end
    )
  end

  defp split([""], parts, acc), do: {Enum.reverse(acc), parts}
  defp split([tail], parts, acc), do: {Enum.reverse(acc), [tail | parts]}
  defp split([line | rest], parts, acc), do: split(rest, [], [join([line | parts]) | acc])
  defp join(parts), do: parts |> Enum.reverse() |> IO.iodata_to_binary()
end
