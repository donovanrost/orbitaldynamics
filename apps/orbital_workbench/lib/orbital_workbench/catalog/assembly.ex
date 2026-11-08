defmodule OrbitalWorkbench.Catalog.Assembly do
  @moduledoc """
  Compiles a spacecraft design built from catalog parts into what the library consumes:
  payload configurations per request model, planning-study resource models (battery with
  solar generation, reaction wheels, thermal node), budgets, and plain-language issues for
  anything the current models cannot represent.

  A design's assembly is

      %{"bus" => %{"structure_mass_kg", "principal_moments_kg_m2", "base_load_w", "thermal" => %{…},
                   "settling_s", "modes" => %{"maneuver_w", "payload_w"}, "payload_axis",
                   "serve_during_uplink"},
        "parts" => [%{"id", "component_id", "quantity", "placement"}]}

  Missing datasheet values never get invented defaults: the model that needs them is left
  out and an issue says which value is missing.
  """
  alias OrbitalWorkbench.Catalog.Kind

  @solar_constant_w_m2 1361.0
  # Study environment assumptions the payload models need; not properties of a part.
  @mirror_environment %{
    "atmospheric_transmission" => 0.8,
    "solar_irradiance_w_m2" => 1361,
    "solar_angular_diameter_deg" => 0.53
  }
  @phases ~w(activity brake hold continuation slew_accelerate slew_cruise slew_decelerate settle ramp_to_tracking)

  def empty,
    do: %{
      "bus" => %{
        "structure_mass_kg" => 0,
        "principal_moments_kg_m2" => [50, 50, 50],
        "base_load_w" => 0,
        "thermal" => %{
          "heat_capacity_j_k" => 5000,
          # Enough rejection to hold a ~60 W bus near 303 K against a 290 K sink.
          "conductance_w_k" => 5,
          "sink_temperature_k" => 290,
          "initial_temperature_k" => 295,
          "minimum_temperature_k" => 273,
          "maximum_temperature_k" => 318
        },
        # How the design operates in detailed planning. A missing mode load means "same as standby".
        "settling_s" => 5,
        "modes" => %{"maneuver_w" => nil, "payload_w" => nil},
        "payload_axis" => [0, 0, 1],
        # False when a ground station pass stops the spacecraft serving (antenna vs mirror pointing).
        "serve_during_uplink" => true
      },
      "parts" => [],
      # The design's own limits; budgets are drawn against them.
      "targets" => %{"mass_kg" => nil}
    }

  @doc "`components` maps component id to `%Component{}`."
  def compile(nil, _components), do: nil

  def compile(assembly, components) do
    bus = assembly["bus"] || %{}
    parts = Enum.flat_map(assembly["parts"] || [], &resolve(&1, components))
    by_kind = Enum.group_by(parts, & &1.kind)

    issues =
      for p <- assembly["parts"] || [],
          not Map.has_key?(components, p["component_id"]),
          do: issue(:error, "A part references a component that no longer exists.")

    {battery, battery_issues} =
      battery(
        by_kind["battery"] || [],
        by_kind["solar_panel"] || [],
        by_kind["reaction_wheel"] || [],
        bus
      )

    {wheels, wheel_issues} = wheels(by_kind["reaction_wheel"] || [], bus)
    {payloads, payload_issues} = payloads(by_kind)
    thermal = thermal(bus["thermal"])

    %{
      "budgets" => Map.put(budgets(parts, bus), "targets", assembly["targets"] || %{}),
      "payloads" => payloads,
      "resource_models" => Enum.reject([battery, wheels, thermal], &is_nil/1),
      "issues" => issues ++ battery_issues ++ wheel_issues ++ payload_issues
    }
  end

  # Each part expands to one entry per unit, carrying its component and placement.
  defp resolve(part, components) do
    case components[part["component_id"]] do
      nil ->
        []

      c ->
        List.duplicate(
          %{kind: c.kind, component: c, placement: part["placement"] || %{}, part: part},
          max(part["quantity"] || 1, 0)
        )
    end
  end

  defp v(entry, field), do: Kind.value(entry.component, field)
  defp sum(entries, field), do: entries |> Enum.map(&(v(&1, field) || 0)) |> Enum.sum()
  defp issue(severity, message), do: %{"severity" => to_string(severity), "message" => message}

  defp missing(entries, fields, what) do
    for e <- entries,
        f <- fields,
        v(e, f) == nil,
        uniq: true,
        do:
          issue(
            :warning,
            "#{e.component.name}: no #{String.replace(f, "_", " ")} on its datasheet, so #{what} is left out."
          )
  end

  defp budgets(parts, bus) do
    by_kind = Enum.group_by(parts, & &1.kind)
    panels = by_kind["solar_panel"] || []
    batteries = by_kind["battery"] || []
    wheels = by_kind["reaction_wheel"] || []
    conditioning = Enum.find_value(panels, &v(&1, "conditioning_efficiency")) || 1.0

    %{
      "mass_kg" => (bus["structure_mass_kg"] || 0) + sum(parts, "mass_kg"),
      "mass_by_kind" =>
        Map.new(by_kind, fn {k, es} -> {k, sum(es, "mass_kg")} end)
        |> Map.put("structure", bus["structure_mass_kg"] || 0),
      "battery_capacity_wh" => sum(batteries, "capacity_wh"),
      "battery_usable_wh" =>
        Enum.reduce(
          batteries,
          0,
          &((v(&1, "capacity_wh") || 0) * (v(&1, "max_depth_of_discharge") || 0) + &2)
        ),
      "solar_peak_w" =>
        Enum.reduce(
          panels,
          0,
          &((v(&1, "area_m2") || 0) * (v(&1, "cell_efficiency") || 0) * @solar_constant_w_m2 *
              conditioning + &2)
        ),
      "steady_load_w" => (bus["base_load_w"] || 0) + sum(wheels, "steady_power_w"),
      "wheel_count" => length(wheels),
      "wheel_momentum_nms" => Enum.map(wheels, &v(&1, "momentum_capacity_nms"))
    }
  end

  defp battery([], _panels, _wheels, _bus),
    do: {nil, [issue(:info, "No battery: energy is not modelled for this design.")]}

  defp battery(packs, panels, wheels, bus) do
    gaps =
      missing(
        packs,
        ~w(capacity_wh max_depth_of_discharge charge_efficiency discharge_efficiency),
        "the battery model"
      )

    if gaps != [] do
      {nil, gaps}
    else
      capacity = sum(packs, "capacity_wh")
      # Capacity-weighted efficiencies; the reserve is what no pack may discharge into.
      weighted = fn f ->
        Enum.reduce(packs, 0, &(v(&1, f) * v(&1, "capacity_wh") + &2)) / capacity
      end

      reserve =
        Enum.reduce(
          packs,
          0,
          &(v(&1, "capacity_wh") * (1 - v(&1, "max_depth_of_discharge")) + &2)
        )

      load = (bus["base_load_w"] || 0) + sum(wheels, "steady_power_w")
      {generation, gen_issues} = generation(panels)

      {%{
         "id" => "battery",
         "model" => "battery",
         "configuration" => %{
           "initial_wh" => capacity,
           "capacity_wh" => capacity,
           "reserve_wh" => reserve,
           "charge_efficiency" => weighted.("charge_efficiency"),
           "discharge_efficiency" => weighted.("discharge_efficiency"),
           "phase_load_w" => Map.new(@phases -- ["continuation"], &{&1, load}),
           "generation" => generation
         }
       }, gen_issues}
    end
  end

  defp generation([]),
    do:
      {%{"kind" => "constant", "power_w" => 0},
       [issue(:info, "No solar panels: the battery only discharges.")]}

  defp generation(panels) do
    gaps = missing(panels, ~w(area_m2 cell_efficiency), "solar generation")

    efficiencies =
      panels
      |> Enum.map(&v(&1, "conditioning_efficiency"))
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

    mixed =
      if length(efficiencies) > 1,
        do: [
          issue(
            :warning,
            "Panels have different conditioning efficiencies; the model applies one to the whole array (using #{Enum.min(efficiencies)})."
          )
        ],
        else: []

    usable = Enum.filter(panels, &(v(&1, "area_m2") && v(&1, "cell_efficiency")))

    if usable == [] do
      {%{"kind" => "constant", "power_w" => 0}, gaps}
    else
      {%{
         "kind" => "solar_array",
         "shadow_model" => "cylindrical_point_sun",
         "bus_efficiency" => Enum.min(efficiencies, fn -> 1.0 end),
         "solar_irradiance_w_m2" => @solar_constant_w_m2,
         "panels" =>
           usable
           |> Enum.with_index(1)
           |> Enum.map(fn {e, i} ->
             %{
               "id" => "panel-#{i}",
               "area_m2" => v(e, "area_m2"),
               "efficiency" => v(e, "cell_efficiency"),
               "normal_body" => unit(e.placement["normal"] || [0, 0, -1])
             }
           end)
       }, gaps ++ mixed}
    end
  end

  defp wheels([], _bus), do: {nil, []}

  defp wheels(units, bus) do
    gaps = missing(units, ~w(momentum_capacity_nms max_torque_nm), "the reaction wheel model")
    axes = Enum.map(units, &unit(&1.placement["axis"] || [1, 0, 0]))

    cond do
      gaps != [] ->
        {nil, gaps}

      length(units) != 3 ->
        {nil,
         [
           issue(
             :warning,
             "The reaction wheel model needs exactly three wheels; this design has #{length(units)}. Arrays of other sizes need library work."
           )
         ]}

      not orthogonal?(axes) ->
        {nil,
         [
           issue(
             :warning,
             "The reaction wheel model needs three orthogonal wheel axes; these are not. Skewed arrays need library work."
           )
         ]}

      true ->
        {%{
           "id" => "wheels",
           "model" => "reaction_wheels",
           "configuration" => %{
             "frame" => "body_principal_axes",
             "wheel_axes_body" => axes,
             "principal_moments_kg_m2" => bus["principal_moments_kg_m2"] || [50, 50, 50],
             "initial_momentum_nms" => [0, 0, 0],
             "momentum_capacity_nms" => Enum.map(units, &v(&1, "momentum_capacity_nms")),
             "max_motor_torque_nm" => Enum.map(units, &v(&1, "max_torque_nm")),
             "disturbance_torque_body_nm" => [0, 0, 0],
             "max_unload_torque_body_nm" => [0, 0, 0],
             "unload_modes" => %{}
           }
         }, []}
    end
  end

  defp thermal(nil), do: nil

  defp thermal(t) do
    keys =
      ~w(heat_capacity_j_k conductance_w_k sink_temperature_k initial_temperature_k minimum_temperature_k maximum_temperature_k)

    if Enum.all?(keys, &is_number(t[&1])),
      do: %{
        "id" => "node",
        "model" => "thermal",
        "configuration" =>
          Map.take(t, keys) |> Map.put("phase_heat_w", Map.new(@phases, &{&1, 0}))
      },
      else: nil
  end

  defp payloads(by_kind) do
    mirrors = by_kind["illumination_mirror"] || []
    cameras = by_kind["imaging_camera"] || []

    {mirror, mirror_issues} =
      single(
        mirrors,
        "illumination",
        ~w(mirror_area_m2 mirror_max_dimension_m reflectivity max_mirror_incidence_deg max_tracking_rate_deg_s),
        fn e ->
          Map.merge(
            @mirror_environment,
            Map.new(
              ~w(mirror_area_m2 mirror_max_dimension_m reflectivity max_mirror_incidence_deg max_tracking_rate_deg_s),
              &{&1, v(e, &1)}
            )
          )
        end
      )

    {camera, camera_issues} =
      single(
        cameras,
        "imaging",
        ~w(field_of_view_deg pixels_across max_off_nadir_deg max_tracking_rate_deg_s),
        fn e ->
          Map.new(
            ~w(field_of_view_deg pixels_across max_off_nadir_deg max_tracking_rate_deg_s),
            &{&1, v(e, &1)}
          )
        end
      )

    {%{"illumination" => mirror, "imaging" => camera}
     |> Enum.reject(fn {_, c} -> c == nil end)
     |> Map.new(), mirror_issues ++ camera_issues}
  end

  defp single([], _model, _fields, _build), do: {nil, []}

  defp single([e | rest], model, fields, build) do
    extra =
      if rest != [],
        do: [
          issue(
            :warning,
            "The #{model} model takes one payload per spacecraft; only #{e.component.name} is used."
          )
        ],
        else: []

    gaps = missing([e], fields, "the #{model} payload")
    if gaps == [], do: {build.(e), extra}, else: {nil, gaps ++ extra}
  end

  defp unit([x, y, z]) do
    n = :math.sqrt(x * x + y * y + z * z)
    if n == 0, do: [1.0, 0.0, 0.0], else: [x / n, y / n, z / n]
  end

  defp unit(_), do: [1.0, 0.0, 0.0]

  defp orthogonal?([a, b, c]),
    do: Enum.all?([{a, b}, {a, c}, {b, c}], fn {p, q} -> abs(dot(p, q)) < 1.0e-6 end)

  defp dot([a, b, c], [x, y, z]), do: a * x + b * y + c * z
end
