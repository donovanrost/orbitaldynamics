defmodule OrbitalWorkbench.Catalog.Intent do
  @moduledoc "Translate editable lines and bus assumptions into a pinned spacecraft design."
  alias Orbital.MissionAnalysis.Models.Registry
  alias Orbital.Artifact.Encoding

  @thermal %{
    "heat_capacity_j_k" => "J/K",
    "conductance_w_k" => "W/K",
    "minimum_temperature_k" => "K",
    "maximum_temperature_k" => "K"
  }
  def empty,
    do: %{
      "bus" => %{
        "structure_mass_kg" => 0,
        "principal_moments_kg_m2" => [50, 50, 50],
        "thermal" => %{
          "heat_capacity_j_k" => 5000,
          # Enough rejection to hold a ~60 W bus near 303 K against a 290 K sink.
          "conductance_w_k" => 5,
          "minimum_temperature_k" => 273,
          "maximum_temperature_k" => 318
        },
        # How the design operates in detailed planning. A missing mode load means "same as standby".
        "settling_s" => 5,
        "payload_axis" => [0, 0, 1],
        # False when a ground station pass stops the spacecraft serving (antenna vs mirror pointing).
        "serve_during_uplink" => true
      },
      "parts" => [],
      # The design's own limits; budgets are drawn against them.
      "targets" => %{"mass_kg" => nil}
    }

  def source(basis), do: %{"transcription" => "assumed", "basis" => basis}

  def input(value, unit, basis \\ "Workbench design setting") do
    p = %{"value" => value, "source" => source(basis)}
    if unit, do: Map.put(p, "unit", unit), else: p
  end

  def seed(a, parts) do
    counts = Enum.frequencies_by(a["parts"], & &1["id"])

    lines =
      for {l, i} <- Enum.with_index(a["parts"]) do
        if counts[l["id"]] == 1 and is_binary(l["id"]) and
             Regex.match?(~r/^[a-z][a-z0-9]*(?:_[a-z0-9]+)*$/, l["id"]),
           do: l,
           else: Map.put(l, "id", "line_#{i}_" <> String.slice(Encoding.content_digest(l), 0, 10))
      end

    a = Map.put(a, "parts", lines)
    {defaults, _, _} = seeds(a, parts)
    Map.put(a, "parameters", Map.merge(defaults, a["parameters"] || %{}))
  end

  defp seeds(a, parts) do
    registry = Registry.models()

    specs =
      for line <- a["parts"],
          c = parts[line["component_id"]],
          b <- c.bindings,
          model = b["model"]["id"],
          {name, unit} <- parameters(registry[model], model) do
        key = if name == "bus_efficiency", do: "conditioning_efficiency", else: name
        f = c.record["facts"][key]

        p =
          if f && f["unit"] == unit && is_number(f["value"]),
            do: input(f["value"], unit, origin(c, key))

        {name, unit, p}
      end

    units = Map.new(specs, fn {k, u, _} -> {k, u} end)

    units =
      for line <- a["parts"], c = parts[line["component_id"]], b <- c.bindings, reduce: units do
        acc ->
          case b["model"]["id"] do
            "mission_reference.power_conditioning" ->
              Map.delete(acc, "bus_efficiency")

            "mission_analysis.resource.battery" ->
              d =
                Enum.find(
                  OrbitalWorkbench.Catalog.Bindings.declarations(c.kind),
                  &(&1["model"] == b["model"])
                )

              for {k, p} <- d["binding_parameters"],
                  p["unit"] == "1",
                  not Map.has_key?(b["parameters"], k),
                  into: acc,
                  do: {k, p["unit"]}

            _ ->
              acc
          end
      end

    grouped =
      for {k, _, p} <- specs, p, reduce: %{} do
        acc -> Map.update(acc, k, [p], &[p | &1])
      end

    defaults = Map.new(grouped, fn {k, ps} -> {k, Enum.min_by(ps, & &1["value"])} end)

    issues =
      for {k, ps} <- grouped,
          values = Enum.uniq(Enum.map(ps, & &1["value"])),
          length(values) > 1 or
            (get_in(a, ["parameters", k, "value"]) || hd(values)) not in values do
        %{
          "severity" => "info",
          "path" => "$.parameters.#{k}",
          "message" =>
            "#{k} differs across part and design settings. The design value takes precedence, initially seeded from the minimum."
        }
      end

    {defaults, units, issues}
  end

  def origin(c, key), do: "#{c.record["id"]} revision #{c.revision}, fact #{key}"

  defp parameters(nil, "mission_analysis.resource_generation.solar_array"),
    do: %{"bus_efficiency" => "1"}

  defp parameters(nil, _), do: %{}
  defp parameters(module, _), do: module.design_parameters()

  def document(a, parts) do
    {defaults, units, issues} = seeds(a, parts)
    lines = a["parts"]

    instances =
      for line <- lines do
        c = Map.fetch!(parts, line["component_id"])

        instance = %{
          "id" => line["id"],
          "component" => Map.take(c.record, ~w(id record_revision)),
          "bindings" => c.pins,
          "maturity" => "off_the_shelf",
          "quantity" => line["quantity"]
        }

        case OrbitalWorkbench.Catalog.Component.placement(c) do
          nil ->
            instance

          placement ->
            [{key, default}] = Map.to_list(placement)
            mount(instance, line, key, default)
        end
      end

    bus = a["bus"]
    params = Map.merge(defaults, a["parameters"] || %{}) |> Map.take(Map.keys(units))

    params =
      for {k, u} <- @thermal, v = get_in(bus, ["thermal", k]), into: params, do: {k, input(v, u)}

    params =
      if Enum.any?(instances, &get_in(&1, ["mounting", Access.at(0), "axis_body"])) do
        tensor =
          Orbital.Attitude.Motion.Inertia.diagonal(bus["principal_moments_kg_m2"] || [50, 50, 50])

        Map.merge(params, %{
          "inertia_tensor_kg_m2" => input(tensor, "kg.m2"),
          "max_unload_torque_body_nm" => input([0, 0, 0], "N.m")
        })
      else
        params
      end

    zero = source("No growth or margin declared.")

    mass = %{
      "growth_policy" => %{"fractions" => %{"off_the_shelf" => 0}, "source" => zero},
      "system_margin" => %{"fraction" => 0, "source" => zero},
      "allowances" => [
        %{
          "name" => "structure",
          "basis" => "kg",
          "value" => bus["structure_mass_kg"],
          "category" => "off_the_shelf",
          "source" => source("Structure allowance")
        }
      ]
    }

    doc = %{
      "schema_contract" => "spacecraft_design.v2",
      "id" => "workbench.design",
      "design_revision" => Encoding.content_digest([instances, params, mass]),
      "instances" => instances,
      "mass" => mass,
      "parameters" => params
    }

    {doc, units, issues}
  end

  defp mount(instance, line, key, default) do
    v = get_in(line, ["placement", key]) || default
    n = :math.sqrt(Enum.sum_by(v, &(&1 * &1)))

    Map.put(
      instance,
      "mounting",
      List.duplicate(%{(key <> "_body") => Enum.map(v, &(&1 / n))}, line["quantity"])
    )
  end
end
