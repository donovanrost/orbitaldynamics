defmodule Orbital.MissionAnalysis.Resource.ThermalNetwork.Config do
  @moduledoc false
  alias Orbital.Foundation.Arguments, as: A
  alias Orbital.MissionAnalysis.Resource.{Model, Thermal}

  @sigma 5.670374419e-8
  def prepare(asset, scene, c) do
    fields(
      c,
      ~w(nodes couplings phase_heat_w heaters surfaces absolute_tolerance_k max_substeps_per_interval),
      ~w(battery_resource_id battery_node environment)
    )

    nodes = Enum.map(list(c["nodes"], 1, 32), &node!/1)

    ids = Enum.map(nodes, & &1.id)
    index = ids |> Enum.with_index() |> Map.new()
    unless length(ids) == map_size(index), do: raise(ArgumentError, "duplicate thermal node")

    edges =
      for e <- list(c["couplings"], 0, 496) do
        fields(e, ~w(from to conductance_w_k exchange_area_m2))
        i = lookup(index, e["from"])
        j = lookup(index, e["to"])
        if i == j, do: raise(ArgumentError, "thermal self coupling")
        {min(i, j), max(i, j), value(e, "conductance_w_k"), @sigma * value(e, "exchange_area_m2")}
      end

    if length(Enum.uniq_by(edges, fn {i, j, _, _} -> {i, j} end)) != length(edges),
      do: raise(ArgumentError, "duplicate thermal coupling")

    heaters =
      for h <- list(c["heaters"], 0, 16) do
        fields(h, ~w(id node power_w on_k off_k initially_on), ~w(enabled_modes))
        on = A.positive!(h["on_k"], "on_k")
        off = A.positive!(h["off_k"], "off_k")

        unless on < off and is_boolean(h["initially_on"]),
          do: raise(ArgumentError, "invalid thermostat")

        modes =
          if Map.has_key?(h, "enabled_modes"),
            do: Enum.map(list(h["enabled_modes"], 1, 2048), &A.id!/1)

        %{
          id: A.id!(h["id"]),
          index: lookup(index, h["node"]),
          on: on,
          off: off,
          initial: h["initially_on"],
          power: A.positive!(h["power_w"], "power_w"),
          modes: modes
        }
      end

    if length(Enum.uniq_by(heaters, & &1.id)) != length(heaters),
      do: raise(ArgumentError, "duplicate heater")

    node = if Map.has_key?(c, "battery_node"), do: lookup(index, c["battery_node"])

    if (heaters != [] or not is_nil(node)) and not Map.has_key?(c, "battery_resource_id"),
      do: raise(ArgumentError, "heaters or cell heat require a battery resource")

    battery_id = if Map.has_key?(c, "battery_resource_id"), do: A.id!(c["battery_resource_id"])
    unless is_map(c["phase_heat_w"]), do: raise(ArgumentError, "missing phase heat")

    phases =
      Map.new(c["phase_heat_w"], fn {phase, m} ->
        unless phase in Model.phases(), do: raise(ArgumentError, "unknown phase")
        {phase, loads(m, index)}
      end)

    budget = c["max_substeps_per_interval"]

    unless is_integer(budget) and budget in 1..4096,
      do: raise(ArgumentError, "invalid thermal substep budget")

    session = %{
      nodes: nodes,
      ids: ids,
      index: index,
      edges: edges,
      heaters: heaters,
      battery_id: battery_id,
      battery_node: node,
      phases: phases,
      tolerance: A.number!(c["absolute_tolerance_k"], "thermal tolerance", 1.0e-12, 1.0),
      budget: budget
    }

    session = environment(session, asset, scene, list(c["surfaces"], 0, 32), c["environment"])
    analytic = length(nodes) == 1 and Enum.all?(Map.get(session, :props, []), &(elem(&1, 3) == 0))
    # Preserve integer-valued extrema, including ties, in the analytic model.
    if analytic do
      [raw] = c["nodes"]
      [n] = nodes
      node = %{n | t: raw["initial_temperature_k"], limits: Map.take(raw, ~w(survival operating))}
      Map.merge(session, %{nodes: [node], analytic: true})
    else
      Map.put(session, :analytic, false)
    end
  end

  defp environment(s, _, _, [], nil), do: s

  defp environment(s, asset, scene, faces, env) do
    fields(
      env,
      ~w(irradiance_w_m2 albedo olr_w_m2 space_temperature_k shadow_model event_search),
      ~w(solar_distance_km solar_radius_km)
    )

    albedo = A.number!(env["albedo"], "albedo", 0, 1)
    ir = value(env, "olr_w_m2")
    space = value(env, "space_temperature_k")

    surfaces =
      Enum.map(faces, fn f ->
        unless is_map(f), do: raise(ArgumentError, "thermal surface must be an object")
        fraction = A.number!(Map.get(f, "exposed_fraction", 1), "exposed fraction", 0, 1)
        {lookup(s.index, f["node"]), fraction, A.number!(f["emissivity"], "emissivity", 0, 1)}
      end)

    solar =
      env
      |> Map.drop(~w(albedo olr_w_m2 space_temperature_k))
      |> Map.put("surfaces", Enum.map(faces, &Map.drop(&1, ~w(node exposed_fraction emissivity))))

    {light, axes} = Thermal.prepare_surfaces(asset, scene, solar)

    props =
      Enum.zip_with([surfaces, faces, axes], fn [{i, f, e}, face, {_, w}] ->
        area = e * face["area_m2"] * f
        {i, w * f * albedo, area * ir, area * @sigma, area * @sigma * :math.pow(space, 4)}
      end)

    Map.merge(s, %{
      "solar_absorption" => solar,
      scene: light.scene,
      illumination: light,
      surfaces: Enum.zip_with(axes, surfaces, fn {axis, w}, {_, f, _} -> {axis, w * f} end),
      props: props
    })
  end

  defp node!(n) do
    fields(n, ~w(id initial_temperature_k heat_capacity_j_k survival operating), ~w(sink))
    id = A.id!(n["id"])
    if byte_size(id) > 200, do: raise(ArgumentError, "thermal node id too long")

    limits =
      Map.new(~w(survival operating), fn k ->
        [lo, hi] = Enum.map(list(n[k], 2, 2), &A.positive!(&1, k))
        if lo > hi, do: raise(ArgumentError, "unordered thermal limits")
        {k, [lo, hi]}
      end)

    [a, b] = limits["survival"]
    [l, h] = limits["operating"]
    unless a <= l and h <= b, do: raise(ArgumentError, "operating range outside survival")

    {k, sink} =
      case Map.fetch(n, "sink") do
        :error ->
          {0.0, nil}

        {:ok, v} ->
          fields(v, ~w(conductance_w_k temperature_k))
          {value(v, "conductance_w_k"), A.positive!(v["temperature_k"], "sink")}
      end

    %{
      id: id,
      c: A.positive!(n["heat_capacity_j_k"], "capacity"),
      t: A.positive!(n["initial_temperature_k"], "temperature"),
      k: k,
      sink: sink,
      limits: limits
    }
  end

  # Check declared mode inputs before scheduling. Missing inputs retain
  # the regular unknown-result semantics of sampled resource replay.
  def validate_mode!(s, parameters) do
    mode_terms(
      s,
      Map.get(parameters, "network_heat_w", %{}),
      Map.get(parameters, "network_rejection_w_k", %{}),
      Map.get(parameters, "network_operating", []),
      %{}
    )

    :ok
  end

  def inputs(s, mode, phase) do
    with %{
           "parameters" => %{
             "network_heat_w" => heat,
             "network_rejection_w_k" => reject,
             "network_operating" => active
           }
         } <- mode,
         {:ok, extra} <- Map.fetch(s.phases, phase) do
      nodes = mode_terms(s, heat, reject, active, extra)
      {:ok, nodes, active}
    else
      _ -> :unknown
    end
  end

  defp mode_terms(s, heat, reject, active, extra) do
    heat = loads(heat, s.index)
    reject = loads(reject, s.index)
    Enum.each(list(active, 0, 32), &lookup(s.index, &1))

    for n <- s.nodes do
      q = Map.get(heat, n.id, 0.0) + Map.get(extra, n.id, 0.0)
      k = n.k + Map.get(reject, n.id, 0.0)
      if k > 0 and is_nil(n.sink), do: raise(ArgumentError, "rejection requires a sink")
      {n.c, q, k, n.sink || 0.0, 0.0}
    end
  end

  defp loads(m, index) when is_map(m),
    do:
      Map.new(m, fn {id, w} ->
        lookup(index, id)
        {id, A.number!(w, id, 0, 1.0e12)}
      end)

  defp loads(_, _), do: raise(ArgumentError, "invalid network loads")
  defp lookup(index, id), do: Map.get(index, id) || raise(ArgumentError, "unknown thermal node")

  defp fields(m, required, optional \\ []) do
    unless is_map(m), do: raise(ArgumentError, "thermal object required")
    A.fields!(m, required ++ Map.keys(Map.take(m, optional)), "thermal network")
  end

  defp value(m, k), do: A.number!(m[k], k, 0, 1.0e12)
  defp list(xs, a, b) when is_list(xs) and length(xs) >= a and length(xs) <= b, do: xs
  defp list(_, _, _), do: raise(ArgumentError, "invalid thermal list size")
end
