defmodule Orbital.ManeuverDesign.Budget.Replay do
  @moduledoc false
  alias Orbital.ManeuverDesign.Native

  def run(system, demands, pending) do
    names = Map.keys(system.modes)
    modes = index(names)
    ids = names |> Enum.flat_map(&system.modes[&1].units) |> Enum.map(& &1["id"]) |> Enum.uniq()
    units = index(ids)
    points = Enum.map(names, &point(system.modes[&1], units))

    {inputs, keys} =
      Enum.map_reduce(demands, %{}, fn demand, keys ->
        {key, keys} = intern(demand.key, keys)
        mode = Map.fetch!(modes, demand.fields["mode"])
        window = optional(demand.fields["window_s"])
        {{demand.index, mode, window, cost(demand.cost, key, demand.before)}, keys}
      end)

    masses = {system.floor_kg * 1.0, system.usable_kg * 1.0}

    case Native.budget(masses, points, inputs, terminal(pending, keys)) do
      {:ok, consumed, usable, capacities, impulses, rows} ->
        totals =
          for {id, value} <- Enum.zip(ids, impulses), value != nil, into: %{}, do: {id, value}

        {:ok,
         %{
           consumed: consumed,
           usable: usable,
           capacities: Map.new(Enum.zip(names, capacities)),
           impulses: totals,
           rows: rows,
           ids: List.to_tuple(ids)
         }}

      :pending ->
        {index, _, _, reason} = pending
        {:error, {reason, index}}

      {:error, _} = error ->
        error
    end
  rescue
    ArithmeticError -> {:error, :invalid_system}
  end

  defp index(values), do: values |> Enum.with_index() |> Map.new()

  # Identity is the complete ground key. Only the replay decides whether a
  # repeated key was actually reached before exhaustion.
  defp intern(nil, keys), do: {nil, keys}

  defp intern(key, keys) do
    case Map.fetch(keys, key) do
      {:ok, token} -> {token, keys}
      :error -> {map_size(keys), Map.put(keys, key, map_size(keys))}
    end
  end

  defp terminal(nil, _), do: nil
  defp terminal({index, key, stale, _}, keys), do: {index, elem(intern(key, keys), 0), stale}

  defp point(p, units) do
    ratings =
      for u <- p.units do
        {Map.fetch!(units, u["id"]), u["thrust_n"] * 1.0, optional(u["minimum_impulse_ns"]),
         optional(u["max_firing_s"]), optional(u["qualified_impulse_ns"]),
         optional(u["max_duty_fraction"])}
      end

    {p.thrust_n * 1.0, p.isp_s * 1.0, p.mass_flow_kg_s * 1.0, List.to_tuple(p.axis_body), ratings}
  end

  defp optional(n) when is_number(n), do: n * 1.0
  defp optional(_), do: nil

  defp cost({:impulse, dv}, key, before), do: {:impulse, key, before, dv}
  defp cost({:finite, dv, duration}, key, before), do: {:finite, key, before, dv, duration}

  defp cost({:allocation, {kind, v, factor}, margin, value}, _, _) do
    measure = if kind in [:mass, :dv], do: {kind, v}, else: {kind, v, factor}
    {:allocation, measure, if(margin == :none, do: :none, else: {margin, value})}
  end
end
