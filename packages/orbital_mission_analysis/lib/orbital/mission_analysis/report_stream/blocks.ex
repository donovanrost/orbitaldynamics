defmodule Orbital.MissionAnalysis.ReportStream.Blocks do
  @moduledoc false
  alias Orbital.MissionAnalysis.ReportData
  alias Orbital.MissionAnalysis.ReportStream.Dictionary

  # Group related evidence before encoding so a transition and its assessment,
  # or a resource model and its diagnostics, can share the same dictionary.
  # The original positions are part of the payload. No opportunity is needed
  # for an asset to contribute a record.
  @lists %{
    "transitions" => ~w(attitude_planning transitions),
    "solar" => ~w(solar_generation_diagnostics models),
    "activities" => ~w(activities),
    "selection_decisions" => ~w(selection_decisions)
  }
  @maps %{
    "resources" => ~w(attitude_planning resource_feasibility assets),
    "coverage" => ~w(attitude_planning horizon_coverage assets),
    "standby" => ~w(attitude_planning standby_certificates)
  }
  @paths Enum.sort(Map.merge(@lists, @maps))
  @target 4_194_304

  def split(report) do
    {head, groups, counts} =
      Enum.reduce(@paths, {report, %{}, %{}}, fn {key, path}, {head, groups, counts} ->
        case field(head, path) do
          [_ | _] = rows when is_map_key(@lists, key) ->
            {groups, count} =
              Enum.reduce(rows, {groups, 0}, fn row, {acc, i} ->
                {add(acc, row["asset_id"], {key, i, row}), i + 1}
              end)

            {put_in(head, path, []), groups, Map.put(counts, key, count)}

          assets when is_map(assets) and map_size(assets) > 0 and is_map_key(@maps, key) ->
            groups =
              Enum.reduce(assets, groups, fn {id, row}, acc ->
                add(acc, id, {key, id, row})
              end)

            {put_in(head, path, %{}), groups, Map.put(counts, key, map_size(assets))}

          _ ->
            {head, groups, counts}
        end
      end)

    blocks =
      groups
      |> Enum.sort_by(&elem(&1, 0))
      |> Stream.flat_map(fn {_, entries} -> Enum.reverse(entries) end)
      |> Stream.chunk_while({[], 0}, &chunk/2, fn {items, _} ->
        {:cont, Enum.reverse(items), nil}
      end)
      |> Stream.reject(&(&1 == []))

    {head, blocks, counts}
  end

  defp field(value, []), do: value
  defp field(map, [key | path]) when is_map(map), do: field(map[key], path)
  defp field(_, _), do: nil

  defp add(groups, asset, entry), do: Map.update(groups, asset, [entry], &[entry | &1])

  defp chunk(entry, {items, size}) do
    n = :erlang.external_size(entry)

    if size + n > @target and items != [] do
      {:cont, Enum.reverse(items), {[entry], n}}
    else
      {:cont, {[entry | items], size + n}}
    end
  end

  # Limit completed but unwritten work even when the first task stalls.
  def encode(blocks, workers) do
    blocks
    |> Stream.chunk_every(workers)
    |> Stream.flat_map(fn batch ->
      Task.async_stream(batch, &encode_block/1,
        ordered: true,
        max_concurrency: workers,
        timeout: :infinity
      )
    end)
    |> Stream.map(fn
      {:ok, {:error, error, stack}} -> reraise error, stack
      {:ok, result} -> result
    end)
  end

  defp encode_block(entries) do
    rows = Enum.map(entries, fn {key, index, value} -> [key, index, ReportData.encode(value)] end)
    {wire, dict} = Dictionary.encode(rows, %Dictionary{})
    {IO.iodata_to_binary([:json.encode(%{"block" => wire}), "\n"]), dict.total}
  rescue
    error -> {:error, error, __STACKTRACE__}
  end

  def accept(wire, state) do
    {entries, dict} = Dictionary.decode(wire, %Dictionary{})
    state = update_in(state.dict.total, &(&1 + dict.total))

    Enum.reduce(entries, state, fn
      [key, index, value], s
      when (is_map_key(@lists, key) and is_integer(index) and index >= 0 and is_map(value)) or
             (is_map_key(@maps, key) and is_binary(index)) ->
        s = update_in(s.block_counts, &Map.update(&1, key, 1, fn n -> n + 1 end))
        s = if is_map_key(s.counts, key), do: update_in(s.counts[key], &(&1 + 1)), else: s

        if s.mode == :fold do
          s
        else
          items = Map.get(s.blocks, key, %{})
          if is_map_key(items, index), do: raise(ArgumentError, "duplicate report block entry")
          put_in(s.blocks[key], Map.put(items, index, value))
        end

      _, _ ->
        raise ArgumentError, "invalid report block entry"
    end)
  end

  def restore(report, blocks) do
    Enum.reduce(@paths, report, fn {key, path}, report ->
      case Map.fetch(blocks, key) do
        :error ->
          report

        {:ok, items} ->
          value =
            if is_map_key(@lists, key) do
              unless field(report, path) == [], do: raise(ArgumentError, "duplicate report list")

              for i <- 0..(map_size(items) - 1) do
                Map.get(items, i) || raise(ArgumentError, "missing report ordinal")
              end
            else
              unless field(report, path) == %{}, do: raise(ArgumentError, "duplicate report map")
              items
            end

          put_in(report, path, value)
      end
    end)
  end
end
