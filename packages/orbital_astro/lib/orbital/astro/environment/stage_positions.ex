defmodule Orbital.Astro.Environment.StagePositions do
  @moduledoc false
  alias Orbital.Astro.Environment.EphemerisTime

  def plan(forces) do
    requests =
      Enum.flat_map(forces, fn {mod, p} ->
        if function_exported?(mod, :position_handles, 1), do: mod.position_handles(p), else: []
      end)

    unique = Enum.uniq_by(requests, &key/1)

    if length(unique) == length(requests) do
      {forces, nil}
    else
      slots = unique |> Enum.map(&key/1) |> Enum.with_index() |> Map.new()

      bound =
        Enum.map(forces, fn {mod, p} ->
          if function_exported?(mod, :position_handles, 1) do
            indices = Enum.map(mod.position_handles(p), &Map.fetch!(slots, key(&1)))
            {mod, mod.bind_positions(p, indices)}
          else
            {mod, p}
          end
        end)

      [{scale, _} | _] = unique
      # A compiled RHS always shares the scenario's epoch scale.
      handles = Enum.map(unique, fn {^scale, h} -> h end)

      {bound,
       fn t ->
         with tdb when is_number(tdb) <- EphemerisTime.tdb(t, scale),
              do: positions(handles, tdb, [])
       end}
    end
  end

  defp key({scale, h}), do: {scale, h.__struct__, h.target, h.observer, h.axes, h.identity}

  defp positions([], _, acc), do: {:ok, acc |> Enum.reverse() |> List.to_tuple()}

  defp positions([h | rest], tdb, acc) do
    with {_, _, _} = p <- h.__struct__.position(h, tdb), do: positions(rest, tdb, [p | acc])
  end

  def position(slot, _tdb, stage) when is_integer(slot), do: elem(stage, slot)
  def position(h, tdb, nil), do: h.__struct__.position(h, tdb)
  def time(_t, _scale, stage) when is_tuple(stage), do: :prepared
  def time(t, scale, nil), do: EphemerisTime.tdb(t, scale)
end
