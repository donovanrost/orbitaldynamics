defmodule OrbitalWorkbench.Catalog do
  @moduledoc """
  Spacecraft components and the designs built from them.

  Built-in parts ship with the workbench, are read-only and carry illustrative generic values,
  never invented vendor numbers. Team parts are added or duplicated by you; real COTS entries
  are meant to arrive with cited datasheet values (document, revision, page) and a verified
  flag per value.
  """
  import Ecto.Query
  alias OrbitalWorkbench.Repo
  alias OrbitalWorkbench.Catalog.{Assembly, Component, Kind}
  alias OrbitalWorkbench.Workbench.Spacecraft

  def list_components,
    do: Repo.all(from c in Component, order_by: [asc: c.kind, desc: c.origin, asc: c.name])

  def get_component!(id), do: Repo.get!(Component, id)
  def components_map, do: Map.new(list_components(), &{&1.id, &1})

  def create_component(attrs) do
    %Component{}
    |> Component.changeset(Map.put(stringify(attrs), "origin", "team"))
    |> Repo.insert()
  end

  def update_component(id, attrs) do
    case get_component!(id) do
      %Component{origin: "built_in"} ->
        {:error, "Built-in parts are read-only; duplicate one to edit it."}

      c ->
        c |> Component.changeset(Map.drop(stringify(attrs), ["origin", "kind"])) |> Repo.update()
    end
  end

  def duplicate_component(id) do
    c = get_component!(id)

    create_component(%{
      "kind" => c.kind,
      "name" => String.slice("#{c.name} (copy)", 0, 120),
      "manufacturer" => c.manufacturer,
      "part_number" => c.part_number,
      "revision" => c.revision,
      "datasheet" => c.datasheet,
      "sources" => c.sources,
      "notes" => c.notes
    })
  end

  def delete_component(id) do
    c = get_component!(id)

    cond do
      c.origin == "built_in" ->
        {:error, "Built-in parts can't be deleted."}

      used_by(id) != [] ->
        {:error,
         "#{c.name} is used by #{Enum.map_join(used_by(id), ", ", & &1.name)}; remove it there first."}

      true ->
        Repo.delete(c)
    end
  end

  @doc "Designs whose assembly includes this component."
  def used_by(component_id) do
    Repo.all(from s in Spacecraft, where: not is_nil(s.assembly))
    |> Enum.filter(fn s ->
      Enum.any?(s.assembly["parts"] || [], &(&1["component_id"] == component_id))
    end)
  end

  @doc "Compiles a design's assembly against the current catalog."
  def compile(%Spacecraft{assembly: nil}), do: nil

  def compile(%Spacecraft{assembly: assembly}, components \\ components_map()),
    do: Assembly.compile(assembly, components)

  @doc """
  Replaces a design's assembly after validating it, then derives the fields today's studies read
  (mass, mirror payload, energy budget) from the compiled parts.
  """
  def save_assembly(%Spacecraft{} = craft, assembly) do
    components = components_map()

    with :ok <- validate_assembly(assembly, components) do
      compiled = Assembly.compile(assembly, components)
      config = derive(craft.configuration, compiled)
      craft |> Spacecraft.changeset(%{assembly: assembly, configuration: config}) |> Repo.update()
    end
  end

  @doc """
  Budgets and new coverage issues if each candidate replaced one part of a design (`line_id`)
  or were added to it (`line_id` nil). Uses the same compiler as saving, so the picker's deltas
  are exactly what choosing the part would give.

  `annotate` receives the design as it would be and its compiled parts, and returns extra fields
  for each preview; callers use it to add verdicts this module doesn't own, such as whether
  detailed planning could fly the result.
  """
  def preview_parts(craft, line_id, candidate_ids, annotate \\ fn _craft, _compiled -> %{} end)

  def preview_parts(%Spacecraft{assembly: assembly} = craft, line_id, candidate_ids, annotate)
      when is_map(assembly) do
    components = components_map()
    base = compile(craft, components)

    Enum.flat_map(candidate_ids, fn id ->
      case components[id] do
        nil ->
          []

        candidate ->
          parts =
            if line_id,
              do:
                Enum.map(
                  assembly["parts"],
                  &if(&1["id"] == line_id, do: Map.put(&1, "component_id", id), else: &1)
                ),
              else:
                assembly["parts"] ++
                  [
                    %{
                      "id" => "preview",
                      "component_id" => id,
                      "quantity" => 1,
                      "placement" => placement_for(candidate, assembly["parts"], components)
                    }
                  ]

          preview = Map.put(trial(craft, parts, base, components, annotate), "component_id", id)

          # An addition also says where the part would go, so applying it matches the preview.
          [
            if(line_id,
              do: preview,
              else: Map.put(preview, "placement", List.last(parts)["placement"])
            )
          ]
      end
    end)
  end

  def preview_parts(_craft, _line_id, _ids, _annotate), do: []

  @doc "The same preview for taking one line off the design."
  def preview_removal(craft, line_id, annotate \\ fn _craft, _compiled -> %{} end)

  def preview_removal(%Spacecraft{assembly: assembly} = craft, line_id, annotate)
      when is_map(assembly) do
    components = components_map()
    parts = Enum.reject(assembly["parts"], &(&1["id"] == line_id))

    if length(parts) == length(assembly["parts"]),
      do: nil,
      else: trial(craft, parts, compile(craft, components), components, annotate)
  end

  def preview_removal(_craft, _line_id, _annotate), do: nil

  @body_axes [[1, 0, 0], [0, 1, 0], [0, 0, 1]]

  @doc """
  Where a newly added part goes. A reaction wheel takes the first body axis no installed wheel
  spins about, so adding wheels one at a time builds a working three-axis set; other kinds use
  their default placement.
  """
  def placement_for(%{kind: "reaction_wheel"} = candidate, parts, components) do
    taken =
      for p <- parts,
          components[p["component_id"]] && components[p["component_id"]].kind == "reaction_wheel",
          _ <- 1..max(p["quantity"] || 1, 1),
          do: get_in(p, ["placement", "axis"]) || [1, 0, 0]

    case Enum.find(@body_axes, fn axis -> not Enum.any?(taken, &parallel?(&1, axis)) end) do
      nil -> Kind.fetch(candidate.kind).default_placement()
      axis -> %{"axis" => axis}
    end
  end

  def placement_for(candidate, _parts, _components),
    do: Kind.fetch(candidate.kind).default_placement()

  defp parallel?([a, b, c] = v, [x, y, z] = w) do
    norm =
      :math.sqrt(Enum.sum(Enum.map(v, &(&1 * &1)))) *
        :math.sqrt(Enum.sum(Enum.map(w, &(&1 * &1))))

    norm > 0 and abs(a * x + b * y + c * z) / norm > 0.999
  end

  defp parallel?(_, _), do: false

  defp trial(craft, parts, base, components, annotate) do
    assembly = Map.put(craft.assembly, "parts", parts)
    compiled = Assembly.compile(assembly, components)

    Map.merge(
      %{
        "budgets" => compiled["budgets"],
        "new_issues" => Enum.reject(compiled["issues"], &(&1 in base["issues"]))
      },
      annotate.(%{craft | assembly: assembly}, compiled)
    )
  end

  @doc "Starts a parts list for a design that was defined by flat fields, keeping its mirror as a team part."
  def build_from_parts(%Spacecraft{assembly: nil} = craft) do
    mirror = get_in(craft.configuration, ["payloads", "illumination"]) || %{}

    fields =
      ~w(mirror_area_m2 mirror_max_dimension_m reflectivity max_mirror_incidence_deg max_tracking_rate_deg_s)

    with {:ok, part} <-
           create_component(%{
             "kind" => "illumination_mirror",
             "name" => String.slice("Mirror from #{craft.name}", 0, 120),
             "datasheet" =>
               Map.new(
                 for(
                   f <- fields,
                   is_number(mirror[f]),
                   do: {f, %{"value" => mirror[f], "verified" => false}}
                 )
               ),
             "notes" => "Created from the design's original mirror values."
           }) do
      assembly =
        Assembly.empty()
        |> put_in(["bus", "structure_mass_kg"], craft.configuration["dry_mass_kg"] || 0)
        |> Map.put("parts", [
          %{"id" => "p1", "component_id" => part.id, "quantity" => 1, "placement" => nil}
        ])

      save_assembly(craft, assembly)
    end
  end

  def build_from_parts(%Spacecraft{} = craft), do: {:ok, craft}

  @doc "Library configuration from the current parts; field-defined designs keep their saved values."
  def configuration(craft, compiled \\ nil)
  def configuration(%Spacecraft{assembly: nil, configuration: config}, _compiled), do: config

  def configuration(%Spacecraft{} = craft, compiled),
    do: derive(craft.configuration, compiled || compile(craft))

  defp derive(config, compiled) do
    config
    |> Map.put("dry_mass_kg", compiled["budgets"]["mass_kg"])
    |> Map.put("payloads", compiled["payloads"])
    |> Map.put(
      "resource_budgets",
      Map.put(
        config["resource_budgets"] || %{},
        "energy_wh",
        compiled["budgets"]["battery_usable_wh"]
      )
    )
  end

  defp validate_assembly(%{"parts" => parts, "bus" => bus} = assembly, components)
       when is_list(parts) and is_map(bus) do
    targets = assembly["targets"] || %{}

    cond do
      length(parts) > 64 ->
        {:error, "A design can have at most 64 parts."}

      Enum.any?(parts, &(not Map.has_key?(components, &1["component_id"]))) ->
        {:error, "A part references a component that doesn't exist."}

      Enum.any?(parts, &(not (is_integer(&1["quantity"]) and &1["quantity"] in 1..32))) ->
        {:error, "Each part's quantity must be a whole number from 1 to 32."}

      Enum.any?(parts, &bad_vectors?/1) ->
        {:error, "Placement directions must be three numbers that aren't all zero."}

      not (is_number(bus["structure_mass_kg"]) and bus["structure_mass_kg"] >= 0) ->
        {:error, "Structure mass must be zero or more."}

      not (is_nil(bus["settling_s"]) or
               (is_number(bus["settling_s"]) and bus["settling_s"] >= 0 and
                  bus["settling_s"] <= 600)) ->
        {:error, "Settling time must be from 0 to 600 seconds."}

      Enum.any?(~w(base_load_w modes), &Map.has_key?(bus, &1)) or
          Enum.any?(
            ~w(initial_temperature_k sink_temperature_k),
            &Map.has_key?(bus["thermal"] || %{}, &1)
          ) ->
        {:error, "Study operating conditions belong to a mission fleet group."}

      not (is_nil(bus["payload_axis"]) or not bad_vector?(bus["payload_axis"])) ->
        {:error, "The payload axis must be three numbers that aren't all zero."}

      bus["serve_during_uplink"] not in [nil, true, false] ->
        {:error, "Serving during uplink passes must be on or off."}

      not is_map(targets) or
          Enum.any?(Map.values(targets), &(not (is_nil(&1) or (is_number(&1) and &1 > 0)))) ->
        {:error, "Targets must be positive numbers or left empty."}

      true ->
        :ok
    end
  end

  defp validate_assembly(_, _), do: {:error, "An assembly needs a bus and a list of parts."}

  defp bad_vectors?(part), do: Enum.any?(Map.values(part["placement"] || %{}), &bad_vector?/1)

  defp bad_vector?([x, y, z]) when is_number(x) and is_number(y) and is_number(z),
    do: x == 0 and y == 0 and z == 0

  defp bad_vector?(_), do: true

  # ---------- built-in generic parts ----------

  @generic_source %{
    "id" => "generic",
    "title" => "Workbench generic part · illustrative values, not a vendor datasheet",
    "revision" => "1"
  }

  @built_ins [
    {"battery", "Generic Li-ion pack · 100 Wh",
     %{
       "capacity_wh" => 100,
       "max_depth_of_discharge" => 0.8,
       "charge_efficiency" => 0.95,
       "discharge_efficiency" => 0.95,
       "mass_kg" => 0.8
     }},
    {"battery", "Generic Li-ion pack · 500 Wh",
     %{
       "capacity_wh" => 500,
       "max_depth_of_discharge" => 0.8,
       "charge_efficiency" => 0.95,
       "discharge_efficiency" => 0.95,
       "mass_kg" => 4.0
     }},
    {"solar_panel", "Generic body panel · 0.5 m²",
     %{
       "area_m2" => 0.5,
       "cell_efficiency" => 0.29,
       "conditioning_efficiency" => 0.9,
       "mass_kg" => 1.2
     }},
    {"solar_panel", "Generic deployable panel · 2 m²",
     %{
       "area_m2" => 2.0,
       "cell_efficiency" => 0.29,
       "conditioning_efficiency" => 0.9,
       "mass_kg" => 4.5
     }},
    {"reaction_wheel", "Generic small wheel · 0.05 N·m·s",
     %{
       "momentum_capacity_nms" => 0.05,
       "max_torque_nm" => 0.005,
       "mass_kg" => 0.25,
       "steady_power_w" => 0.6
     }},
    {"reaction_wheel", "Generic medium wheel · 1 N·m·s",
     %{
       "momentum_capacity_nms" => 1.0,
       "max_torque_nm" => 0.05,
       "mass_kg" => 1.6,
       "steady_power_w" => 3
     }},
    {"reaction_wheel", "Generic large wheel · 12 N·m·s",
     %{
       "momentum_capacity_nms" => 12,
       "max_torque_nm" => 0.2,
       "mass_kg" => 5.0,
       "steady_power_w" => 10
     }},
    {"illumination_mirror", "Generic flat mirror · 400 m²",
     %{
       "mirror_area_m2" => 400,
       "mirror_max_dimension_m" => 20,
       "reflectivity" => 0.9,
       "max_mirror_incidence_deg" => 80,
       "max_tracking_rate_deg_s" => 2,
       "mass_kg" => 60
     }},
    {"imaging_camera", "TriScape100 · example operating assumptions",
     %{
       "focal_length_m" => 0.58,
       "pixel_pitch_m" => 5.5e-6,
       "columns" => 4096,
       "rows" => 3072,
       "bits_per_sample" => 10,
       "compression_ratio" => 1,
       "idle_power_w" => 2.75,
       "imaging_power_w" => 6.75,
       "max_off_nadir_deg" => 30,
       "max_tracking_rate_deg_s" => 1,
       "mass_kg" => 1.26
     }}
  ]

  @doc "Startup seeding: built-in parts ship with the app. Skipped quietly before migrations have run."
  def ensure_built_ins_quietly do
    ensure_built_ins!()
  rescue
    _ -> :skipped
  end

  @doc "Inserts the generic built-in parts that are missing, by name. Never touches team parts."
  def ensure_built_ins! do
    existing =
      MapSet.new(Repo.all(from c in Component, where: c.origin == "built_in", select: c.name))

    for {kind, name, values} <- @built_ins, not MapSet.member?(existing, name) do
      %Component{}
      |> Component.changeset(%{
        "kind" => kind,
        "name" => name,
        "manufacturer" => "Generic",
        "origin" => "built_in",
        "datasheet" =>
          Map.new(values, fn {f, v} ->
            {f, %{"value" => v, "source" => %{"document" => "generic"}, "verified" => false}}
          end),
        "sources" => [@generic_source]
      })
      |> Ecto.Changeset.unique_constraint(:name, name: :components_built_in_name_index)
      # Another process seeding at the same time already inserted it; that's the outcome we want.
      |> Repo.insert()
    end

    :ok
  end

  @doc "Catalog shapes for the client."
  def describe_kinds, do: Enum.map(Kind.all(), &Kind.describe/1)

  defp stringify(attrs), do: Map.new(attrs, fn {k, v} -> {to_string(k), v} end)
end
