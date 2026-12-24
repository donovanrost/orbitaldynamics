defmodule Orbital.MissionAnalysis.Resource.NativeGrid do
  @moduledoc false
  alias Orbital.MissionAnalysis.Native.KernelV2, as: Kernel
  alias Orbital.MissionAnalysis.Support.SampleMesh

  def build(segments, boundaries, step, limit) do
    integer_edges = Enum.filter(boundaries, &is_integer/1)
    edges = for t <- boundaries, into: <<>>, do: <<t::float-native>>

    result =
      Enum.reduce_while(segments, {%{}, 0, 0}, fn s, {counts, n, width} ->
        span = {s.start * 1.0, s.stop * 1.0, step * 1.0}

        # The interval cap also applies before rounded ticks are suppressed.
        stats =
          if ceil((s.stop - s.start) / step) > limit, do: :limit, else: Kernel.stats(span, edges)

        case stats do
          :limit ->
            {:halt, :limit}

          nil ->
            {:halt, nil}

          {k, _} when k + n > limit ->
            {:halt, :limit}

          {k, w} ->
            w =
              if w > width and integer_width?(s, integer_edges, step) do
                SampleMesh.epochs(s.start, s.stop, step, boundaries, :resource)
                |> Stream.chunk_every(2, 1, :discard)
                |> Enum.reduce(0, fn [a, b], old -> max(old, b - a) end)
              else
                w
              end

            {:cont, {Map.put(counts, {s.start, s.stop}, {span, k}), n + k, max(width, w)}}
        end
      end)

    case result do
      nil ->
        nil

      :limit ->
        {:unknown, "resource_interval_limit_exceeded"}

      {counts, n, width} ->
        {:ok,
         %{
           segments: segments,
           edges: edges,
           boundaries: boundaries,
           counts: counts,
           requested: n,
           width: width
         }}
    end
  end

  # A float-only grid cannot distinguish the term type of a tied maximum.
  # Recheck only segments with integer ticks or two mandatory integer edges.
  defp integer_width?(s, edges, step) do
    (is_integer(s.start) and is_integer(step)) or
      Enum.count([s.start, s.stop | edges], &(is_integer(&1) and &1 >= s.start and &1 <= s.stop)) >=
        2
  end
end
