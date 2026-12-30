defmodule Orbital.MissionAnalysis.Resource.ThermalNetwork.Batch do
  @moduledoc false
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionAnalysis.Resource.Native
  alias Orbital.MissionAnalysis.Resource.ThermalNetwork.{Config, Limits}

  def prepare(s, state, segment, times, remaining) do
    cost = if s[:battery], do: 2, else: 1

    with false <-
           s.analytic or is_map_key(s, :surfaces) or is_map_key(s, :drives),
         false <- match?(%{battery: %{session: %{generation_session: %{electrical: _}}}}, s),
         true <- is_nil(s.battery_id) or is_map(s[:battery]),
         true <- remaining >= cost * (length(times) - 1),
         gate when gate in [:enabled, :fleet] <- Budget.replay_gate(cost * (length(times) - 1)),
         true <-
           Enum.chunk_every(times, 2, 1, :discard)
           |> Enum.all?(fn [a, b] -> b > a and b - a == b * 1.0 - a * 1.0 end),
         {:ok, nodes, active} <- Config.inputs(s, segment.mode, segment.phase) do
      heaters =
        for h <- s.heaters,
            do:
              {h.index, h.on, h.off, h.power, is_nil(h.modes) or segment.mode["name"] in h.modes}

      bands =
        for n <- s.nodes,
            do:
              {List.to_tuple(n.limits["survival"]), List.to_tuple(n.limits["operating"]),
               n.id in active}

      params = %{
        nodes: nodes,
        bands: bands,
        edges: s.edges,
        heaters: heaters,
        tolerance: s.tolerance,
        budget: s.budget
      }

      prior =
        for n <- s.nodes do
          history = get_in(state, ["thermal_history", n.id, "limits"]) || %{}

          for {key, _, _} <- Limits.bounds(n, true) do
            old = history[key]
            first = old["first_crossing_s"]
            {old["outside_s"] || 0.0, if(is_number(first), do: first)}
          end
        end

      temps = Enum.map(s.ids, &state["temperature_k"][&1])
      flags = Enum.map(s.heaters, &state["heaters"][&1.id])
      bounds = for n <- s.nodes, do: {n.id, Limits.bounds(n, n.id in active)}

      rows =
        Budget.time_stage("thermal_batch_kernel", fn ->
          paired =
            if s[:battery] do
              Orbital.MissionAnalysis.Resource.Battery.Batch.paired(
                s.battery.session,
                state,
                segment,
                times,
                s.battery_node,
                {params, temps, flags, prior, times}
              )
            end

          cond do
            is_list(paired) -> paired
            is_integer(s.battery_node) -> []
            true -> Native.batch(params, temps, flags, prior, times)
          end
        end)

      {rows, bounds}
    else
      _ -> {[], []}
    end
  rescue
    # The original interval will check bad mode data in callback order.
    ArgumentError -> {[], []}
    ArithmeticError -> {[], []}
  end

  def assess(evidence, bounds, state, start) do
    rows =
      Enum.zip_with(evidence, bounds, fn {lo, hi, dense, details}, {id, limits} ->
        totals =
          Enum.zip_with(limits, details, fn {key, _, _}, {duration, first} ->
            {key, {duration, first || :null}}
          end)
          |> Map.new()

        {id, lo, hi, {dense, dense}, limits, totals}
      end)

    Limits.summarize(rows, start, state["thermal_history"])
  end
end
