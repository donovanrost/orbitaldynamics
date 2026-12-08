defmodule Orbital.MissionReference.TrajectoryBlocks do
  @moduledoc false
  alias Orbital.Astro.Propagators.J2
  alias Orbital.Foundation.Trajectory

  @block_size 64
  @cache_slots 4
  defstruct [:path, :blocks, :size]

  def with_store(fun) do
    path =
      Path.join(
        System.tmp_dir!(),
        "orbital-anchors-" <> Base.url_encode64(:crypto.strong_rand_bytes(18))
      )

    File.mkdir!(path)

    try do
      fun.(path)
    after
      for slot <- 0..(@cache_slots - 1), do: Process.delete({__MODULE__, :block, slot})
      File.rm_rf!(path)
    end
  end

  def propagate!(directory, scenario, step) do
    path = Path.join(directory, Integer.to_string(System.unique_integer([:positive])))

    {:ok, {table, endpoints}, assumptions} =
      J2.propagate_into(scenario, [max_step_s: step], fn states ->
        File.open!(path, [:write, :binary, :exclusive], fn file ->
          {blocks, _, count, first, last} =
            states
            |> Stream.chunk_every(@block_size)
            |> Enum.reduce({[], 0, 0, nil, nil}, fn batch, {blocks, offset, count, first, _} ->
              bytes = :erlang.term_to_binary(List.to_tuple(batch))
              :ok = IO.binwrite(file, bytes)
              len = byte_size(bytes)

              {[{offset, len} | blocks], offset + len, count + length(batch), first || hd(batch),
               List.last(batch)}
            end)

          {%__MODULE__{path: path, size: count, blocks: List.to_tuple(Enum.reverse(blocks))},
           [first, last]}
        end)
      end)

    {%Trajectory{states: endpoints, scenario_id: scenario.id, assumptions: assumptions}, table}
  end

  def fetch(table, index) do
    block = div(index, @block_size)
    key = {table.path, block}
    cache_key = {__MODULE__, :block, rem(block, @cache_slots)}

    states =
      case Process.get(cache_key) do
        {^key, states} ->
          states

        _ ->
          {offset, length} = elem(table.blocks, block)

          states =
            File.open!(table.path, [:read, :raw, :binary], fn file ->
              {:ok, bytes} = :file.pread(file, offset, length)
              :erlang.binary_to_term(bytes, [:safe])
            end)

          Process.put(cache_key, {key, states})
          states
      end

    elem(states, rem(index, @block_size))
  end

  def states(table), do: Stream.map(0..(table.size - 1), &fetch(table, &1))
end
