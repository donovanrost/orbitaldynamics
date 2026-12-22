defmodule Orbital.MissionAnalysis.Models.Loads do
  @moduledoc """
  Compose bus modes with installed payload loads once before scheduling.
  A shared bus mode may serve activities with different data rates. Intern
  the resulting modes by base name and increments, preserving idle bindings.
  """
  def bind(nil, _, _), do: nil
  def bind(%{path_constraints: nil} = policy, _, _), do: policy

  def bind(%{path_constraints: path} = policy, assets, requests) do
    by_id = Map.new(requests, &{&1.id, &1})

    bound =
      Enum.reduce(assets, path.assets, fn asset, acc ->
        plugins =
          for {m, p} <- asset.capabilities,
              Code.ensure_loaded?(m),
              function_exported?(m, :idle_parameters, 1) or
                function_exported?(m, :activity_parameters, 2),
              into: %{},
              do: {m, p}

        if map_size(plugins) == 0 or not Map.has_key?(acc, asset.id),
          do: acc,
          else: Map.update!(acc, asset.id, &compose(&1, plugins, by_id))
      end)

    %{policy | path_constraints: %{path | assets: bound}}
  end

  defp compose(asset, plugins, requests) do
    idle =
      Enum.reduce(plugins, %{}, fn {m, p}, acc ->
        if function_exported?(m, :idle_parameters, 1),
          do: add(acc, m.idle_parameters(p)),
          else: acc
      end)

    modes = Map.new(asset.modes, fn {name, mode} -> {name, add(mode, idle)} end)

    {bindings, {modes, seen}} =
      Enum.map_reduce(Enum.sort(asset.activity_modes), {modes, %{}}, fn {id, base} = binding,
                                                                        {modes, seen} = state ->
        with %{model: m} = r <- requests[id],
             {:ok, p} <- Map.fetch(plugins, m),
             true <- function_exported?(m, :activity_parameters, 2),
             {:ok, bus} <- Map.fetch(modes, base) do
          params = add(bus, m.activity_parameters(r, p))

          case seen[{base, params}] do
            nil ->
              name = "activity_load_#{map_size(seen)}"

              if Map.has_key?(modes, name),
                do: raise(ArgumentError, "reserved payload mode name #{name}")

              {{id, name}, {Map.put(modes, name, params), Map.put(seen, {base, params}, name)}}

            name ->
              {{id, name}, state}
          end
        else
          _ -> {binding, state}
        end
      end)

    # A brake may inherit the bus mode after a collect. Payload increments
    # expire at the activity boundary even when the bus stays in that mode.
    bases = Map.new(seen, fn {{base, _params}, name} -> {name, base} end)
    Map.merge(asset, %{modes: modes, activity_modes: Map.new(bindings), base_modes: bases})
  end

  defp add(bus, increments) do
    increments =
      if bus["payload_power_as_heat"] == true do
        Map.put(increments, "thermal_heat_w", Map.get(increments, "power_load_w", 0))
      else
        increments
      end

    Map.merge(bus, increments, fn
      key, a, b
      when key in ["power_load_w", "data_rate_bit_s", "delivery_rate_bit_s", "thermal_heat_w"] ->
        unless is_number(a) and is_number(b) and a >= 0 and b >= 0,
          do: raise(ArgumentError, "invalid mode load #{key}")

        a + b

      _, a, _ ->
        a
    end)
  end
end
