defmodule Orbital.Astro.Environment.PackedTimeline do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation.CIPTable
  alias Orbital.Astro.Environment.SourceBoundProvider

  # Native-endian f64 rows. Only the position transformation is needed.
  # LOD affects spin (velocity), never the position or Sun direction.
  def pack(dataset) do
    case SourceBoundProvider.timeline(dataset) do
      {:ok, timeline} -> pack_prepared(dataset, timeline)
      _ -> :unsupported
    end
  end

  @doc false
  def pack_prepared(dataset, timeline) do
    with %{
           source: %{provenance: %{column_set: :bulletin_b}} = s,
           cip: %CIPTable{},
           predicted: :allow
         } <- timeline,
         true <- supported?(s.columns) do
      {header, knots, days, _, _} = timeline.packed

      sun =
        for row <- dataset.samples,
            into: <<>>,
            do: floats([row.seconds_since_j2000 | Tuple.to_list(row.sun_position_km)])

      {:ok, {header, knots, sun, days}}
    else
      _ -> :unsupported
    end
  end

  # The native sampler uses a single UTC offset and requires a complete
  # position series. Bulletin B may omit LOD, which only affects velocity.
  defp supported?(columns) do
    offsets = Tuple.to_list(elem(columns, 9))

    Enum.all?(offsets, &(&1 == hd(offsets) and is_number(&1))) and
      Enum.all?(0..4, fn k -> Enum.all?(Tuple.to_list(elem(columns, k)), &is_number/1) end) and
      Enum.all?(6..8, fn k -> Enum.all?(Tuple.to_list(elem(columns, k)), &(&1 == :observed)) end)
  end

  defp floats(xs), do: for(x <- xs, into: <<>>, do: <<x::float-native>>)
end
