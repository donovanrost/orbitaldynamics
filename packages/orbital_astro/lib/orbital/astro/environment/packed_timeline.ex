defmodule Orbital.Astro.Environment.PackedTimeline do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation.{CIPTable, Matrix, Model}
  alias Orbital.Astro.Environment.SourceBoundProvider

  # Native-endian f64 rows. Only the position transformation is needed.
  # LOD affects spin (velocity), never the position or Sun direction.
  def pack(dataset) do
    with {:ok,
          %{
            source: %{provenance: %{column_set: :bulletin_b}} = s,
            cip: %CIPTable{} = cip,
            predicted: :allow
          }} <- SourceBoundProvider.timeline(dataset) do
      bias = Matrix.transpose(Model.bias()) |> Tuple.to_list() |> Enum.flat_map(&Tuple.to_list/1)
      header = floats([cip.first_tt_s, cip.last_tt_s, cip.step_s | bias])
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

  defp floats(xs), do: for(x <- xs, into: <<>>, do: <<x::float-native>>)
end
