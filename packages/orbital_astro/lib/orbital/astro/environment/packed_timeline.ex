defmodule Orbital.Astro.Environment.PackedTimeline do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation.{CIPTable, Matrix, Model}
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
           cip: %CIPTable{} = cip,
           predicted: :allow
         } <- timeline,
         true <- supported?(s.columns) do
      bias = Matrix.transpose(Model.bias()) |> Tuple.to_list() |> Enum.flat_map(&Tuple.to_list/1)
      header = floats([cip.first_tt_s, cip.last_tt_s, cip.step_s | bias])

      header =
        case timeline.corrections do
          nil ->
            header

          {first, h, samples} ->
            knots = for xyz <- Tuple.to_list(samples), into: <<>>, do: floats(Tuple.to_list(xyz))
            <<header::binary, first::float-native, h::float-native, knots::binary>>
        end

      knots = for xyz <- Tuple.to_list(cip.samples), into: <<>>, do: floats(Tuple.to_list(xyz))

      sun =
        for row <- dataset.samples,
            into: <<>>,
            do: floats([row.seconds_since_j2000 | Tuple.to_list(row.sun_position_km)])

      last = s.last_mjd - s.first_mjd

      days =
        for i <- 0..last, into: <<>> do
          utc = (s.first_mjd + i - 51544.5) * 86400
          at = fn col -> elem(elem(s.columns, col), i) end
          # Use the same per-component stencil selection as Series.interpolate.
          flags =
            for k <- [6, 7, 8] do
              if i > 0 and i + 2 <= last and at.(k) != :absent and
                   Enum.all?((i - 1)..(i + 2), &(elem(elem(s.columns, k), &1) == at.(k))),
                 do: 1,
                 else: 0
            end

          floats([utc, at.(9), at.(0), at.(1), at.(2), at.(3), at.(4) | flags])
        end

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
