defmodule Orbital.Evidence.TrajectoryComparison.Oem do
  @moduledoc "Projects one OEM segment into SI trajectory-comparison rows at a specified epoch origin."
  alias Orbital.Ccsds.{Epoch, Ndm.Batch, Oem.Segment}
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
      samples.batches
      |> Tuple.to_list()
      |> Enum.reduce_while({:ok, []}, fn batch, {:ok, rows} ->
        project(batch, 0, elapsed, rows)
      end)
      |> case do
        {:ok, rows} -> {:ok, %{coordinates: coordinates, rows: Enum.reverse(rows)}}
        error -> error
      end
    end
  end

  defp project(%{count: n}, n, _, rows), do: {:cont, {:ok, rows}}

  defp project(batch, i, elapsed, rows) do
    # Whole seconds need no text parsing. Preserve all fractional and leap labels.
    label =
      case Batch.time(batch, i) do
        {:ok, seconds, 0} -> {seconds, "", false}
        _ -> Batch.tag(batch, i)
      end

    case elapsed.(label) do
      {:ok, seconds} ->
        <<x::float, y::float, z::float, vx::float, vy::float, vz::float, _::binary>> =
          Batch.values(batch, i)

        row = {seconds, [1000 * x, 1000 * y, 1000 * z], [1000 * vx, 1000 * vy, 1000 * vz]}
        project(batch, i + 1, elapsed, [row | rows])

      error ->
        {:halt, error}
    end
  end
end
