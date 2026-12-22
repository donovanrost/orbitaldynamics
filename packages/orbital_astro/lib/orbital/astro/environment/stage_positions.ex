defmodule Orbital.Astro.Environment.StagePositions do
  @moduledoc false
  alias Orbital.Astro.Environment.EphemerisTime

  def plan(forces) do
    requests =
      Enum.flat_map(forces, fn {mod, p} ->
        if function_exported?(mod, :position_handles, 1), do: mod.position_handles(p), else: []
      end)

    unique = Enum.uniq_by(requests, &key/1)

    orientations =
      for {mod, p} <- forces,
          function_exported?(mod, :orientation_handle, 1),
          h = mod.orientation_handle(p),
          h != nil,
          do: h

    frames = Enum.uniq(orientations)

    if length(unique) == length(requests) and length(frames) == length(orientations) do
      {forces, nil}
    else
      slots = unique |> Enum.map(&key/1) |> Enum.with_index() |> Map.new()

      frame_slots = frames |> Enum.with_index(length(unique)) |> Map.new()

      bound =
        Enum.map(forces, fn {mod, p} ->
          p =
            if function_exported?(mod, :orientation_handle, 1) and
                 mod.orientation_handle(p) != nil do
              mod.bind_orientation(p, Map.fetch!(frame_slots, mod.orientation_handle(p)))
            else
              p
            end

          if function_exported?(mod, :position_handles, 1) do
            indices = Enum.map(mod.position_handles(p), &Map.fetch!(slots, key(&1)))
            {mod, mod.bind_positions(p, indices)}
          else
            {mod, p}
          end
        end)

      {bound,
       fn t ->
         with {:ok, positions} <- stage_positions(unique, t), do: rotations(frames, t, positions)
       end}
    end
  end

  defp stage_positions([], _), do: {:ok, []}

  defp stage_positions([{scale, _} | _] = unique, t) do
    with tdb when is_number(tdb) <- EphemerisTime.tdb(t, scale), do: positions(unique, tdb, [])
  end

  defp rotations([], _, acc), do: {:ok, acc |> Enum.reverse() |> List.to_tuple()}

  defp rotations([h | rest], t, acc) do
    with {:ok, rotation} <- Orbital.Astro.Environment.BodyFrame.at(h, t, nil),
         do: rotations(rest, t, [rotation | acc])
  end

  defp key({scale, h}), do: {scale, h.__struct__, h.target, h.observer, h.axes, h.identity}

  defp positions([], _, acc), do: {:ok, acc}

  defp positions([{_, h} | rest], tdb, acc) do
    with {_, _, _} = p <- h.__struct__.position(h, tdb), do: positions(rest, tdb, [p | acc])
  end

  def position(slot, _tdb, stage) when is_integer(slot), do: elem(stage, slot)
  def position(h, tdb, nil), do: h.__struct__.position(h, tdb)
  def time(t, scale, stage, h \\ nil)
  def time(_t, _scale, stage, _) when is_tuple(stage), do: :prepared
  def time(t, scale, nil, h), do: EphemerisTime.tdb(t, scale, h)
end
