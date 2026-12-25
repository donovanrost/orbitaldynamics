defmodule Orbital.Evidence.TrajectoryComparison.Oem do
  @moduledoc "Projects one OEM segment into SI trajectory-comparison rows at a specified epoch origin."
  alias Orbital.Ccsds.{Epoch, Oem.Segment}
  alias Orbital.Evidence.TrajectoryComparison

  def series(%Segment{metadata: meta, states: samples}, origin) do
    scale = meta["TIME_SYSTEM"]
    coordinates = TrajectoryComparison.coordinates(meta["REF_FRAME"], scale, origin)
    # Existing Earth-based reference series use the implicit geocentric origin.
    coordinates =
      if meta["CENTER_NAME"] == "EARTH",
        do: coordinates,
        else: Map.put(coordinates, "center_name", meta["CENTER_NAME"])

    coordinates =
      if meta["REF_FRAME_EPOCH"],
        do: Map.put(coordinates, "frame_epoch", meta["REF_FRAME_EPOCH"]),
        else: coordinates

    with {:ok, elapsed} <- Epoch.elapsed_from(origin, scale) do
      Enum.reduce_while(samples, {:ok, []}, fn sample, {:ok, rows} ->
        [epoch, x, y, z, vx, vy, vz | _] = Tuple.to_list(sample)

        case elapsed.(epoch) do
          {:ok, seconds} ->
            row = {seconds, [1000 * x, 1000 * y, 1000 * z], [1000 * vx, 1000 * vy, 1000 * vz]}
            {:cont, {:ok, [row | rows]}}

          error ->
            {:halt, error}
        end
      end)
      |> case do
        {:ok, rows} -> {:ok, %{coordinates: coordinates, rows: Enum.reverse(rows)}}
        error -> error
      end
    end
  end
end
