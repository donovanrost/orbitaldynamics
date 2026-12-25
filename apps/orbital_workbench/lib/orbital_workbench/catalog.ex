defmodule OrbitalWorkbench.Catalog do
  @moduledoc "Component curation, design editing and previews over pinned library artifacts."
  import Ecto.Query
  alias OrbitalWorkbench.Repo
  alias OrbitalWorkbench.Catalog.{Store, Intent, Planner, Bindings, Cache, Component}
  alias OrbitalWorkbench.Workbench.Spacecraft

  defdelegate components_map(), to: Store, as: :all
  def list_components, do: Map.values(components_map())

  def get_component!(id) do
    case Repo.one(
           from c in "components", where: c.id == ^id, select: {c.record_id, c.content_hash}
         ) do
      {_, hash} when is_binary(hash) ->
        Cache.fetch(:component, {id, hash}, fn ->
          {r, b} =
            Repo.one!(
              from r in "component_revisions",
                where: r.content_hash == ^hash,
                select: {r.record, r.bindings}
            )

          OrbitalWorkbench.Catalog.Component.new(id, "team", Jason.decode!(r), Jason.decode!(b))
        end)

      {record_id, nil} ->
        Cache.fetch(:component, {id, record_id}, fn ->
          {_, generic} = Store.generic()
          %{Map.fetch!(generic, record_id) | id: id}
        end)

      nil ->
        c =
          Cache.fetch(:schema, :generic_ids, fn ->
            {_, generic} = Store.generic()
            Map.new(generic, fn {_, c} -> {c.id, c} end)
          end)[id]

        if c && not Repo.exists?(from p in "components", where: p.record_id == ^c.record["id"]),
          do: c,
          else: raise(Ecto.NoResultsError, queryable: "components")
    end
  end

  def inspector(c) do
    Cache.fetch(:inspector, {c.id, c.sha256}, fn ->
      s = Store.inspect_snapshot(c)
      models = MapSet.new(c.bindings, & &1["model"])

      {:ok, report} =
        Orbital.Components.Fidelity.catalog(
          s,
          Enum.filter(Bindings.declarations(c.kind), &MapSet.member?(models, &1["model"]))
        )

      entry = Enum.find(report["entries"], &(&1["component"]["id"] == c.record["id"]))
      selected = Component.selections(c)

      options =
        for d <- Bindings.options(c.record) do
          if selected[d["model"]["variant"]], do: Map.put(d, "status", "bound"), else: d
        end

      %{
        id: c.id,
        name: c.name,
        origin: c.origin,
        record: c.record,
        selections: selected,
        options: options,
        fidelity: entry,
        history: Store.history(c)
      }
    end)
  end

  def warm_inspectors do
    Enum.each(list_components(), &warm_component/1)
  end

  defp warm_component(c) do
    key = if c.origin == "team", do: c.sha256, else: c.record["id"]
    Cache.fetch(:component, {c.id, key}, fn -> c end)
    inspector(c)
  end

  defp save_component(old, attrs) do
    with {:ok, c} <- Store.save(old, attrs) do
      warm_component(c)
      {:ok, c}
    end
  end

  def create_component(attrs), do: save_component(nil, attrs)

  def update_component(id, attrs) do
    case get_component!(id) do
      %{origin: "built_in"} -> {:error, "Built-in parts are read-only. Duplicate one to edit it."}
      c -> save_component(c, attrs)
    end
  end

  def duplicate_component(id) do
    c = get_component!(id)
    r = put_in(c.record, ["part", "name"], c.name <> " (copy)")
    create_component(%{"record" => r, "selections" => selections(c)})
  end

  defdelegate selections(c), to: Component

  def delete_component(id) do
    c = get_component!(id)

    cond do
      c.origin == "built_in" ->
        {:error, "Built-in parts cannot be deleted."}

      used_by(id) != [] ->
        {:error, "#{c.name} is used by #{Enum.map_join(used_by(id), ", ", & &1.name)}."}

      true ->
        Repo.delete_all(from p in "components", where: p.id == ^id)
        {:ok, c}
    end
  end

  def describe_kinds do
    Cache.fetch(:schema, :kinds, fn ->
      ds = Orbital.MissionReference.Design.fidelity_declarations()

      kinds =
        for d <- ds, is_list(d["component_kinds"]), k <- d["component_kinds"], uniq: true, do: k

      for k <- kinds do
        fields =
          for d <- Bindings.declarations(k),
              {id, p} <- d["binding_parameters"],
              do: %{
                id: id,
                label: String.replace(id, "_", " "),
                unit: p["unit"],
                property: p["property"],
                required: p["required"]
              }

        %{id: k, fields: Enum.uniq_by(fields, & &1.id)}
      end
    end)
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
    do: Planner.preview(assembly, components)

  @doc """
  Replaces a design's assembly after validating it, then derives the fields today's studies read
  (mass, mirror payload, energy budget) from the compiled parts.
  """
  def save_assembly(%Spacecraft{} = craft, assembly) do
    components = components_map()

    with :ok <- validate_assembly(assembly, components) do
      assembly = Intent.seed(assembly, components)
      compiled = Planner.preview(assembly, components)
      config = Planner.asset(craft.configuration, compiled)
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

    trials =
      for id <- candidate_ids, candidate = components[id] do
        lines =
          if line_id do
            Enum.map(
              assembly["parts"],
              &if(&1["id"] == line_id, do: Map.put(&1, "component_id", id), else: &1)
            )
          else
            assembly["parts"] ++
              [
                %{
                  "id" => "preview",
                  "component_id" => id,
                  "quantity" => 1,
                  "placement" => placement_for(candidate, assembly["parts"], components)
                }
              ]
          end

        {id, Map.put(assembly, "parts", lines)}
      end

    preview(craft, components, trials, annotate)
    |> Enum.zip_with(trials, fn row, {id, a} ->
      row = Map.put(row, "component_id", id)
      if line_id, do: row, else: Map.put(row, "placement", List.last(a["parts"])["placement"])
    end)
  end

  def preview_parts(_craft, _line_id, _ids, _annotate), do: []

  @doc "The same preview for taking one line off the design."
  def preview_removal(craft, line_id, annotate \\ fn _craft, _compiled -> %{} end)

  def preview_removal(%Spacecraft{assembly: assembly} = craft, line_id, annotate)
      when is_map(assembly) do
    components = components_map()
    parts = Enum.reject(assembly["parts"], &(&1["id"] == line_id))

    if length(parts) != length(assembly["parts"]) do
      [row] = preview(craft, components, [{nil, Map.put(assembly, "parts", parts)}], annotate)
      row
    end
  end

  def preview_removal(_craft, _line_id, _annotate), do: nil

  defp preview(craft, components, trials, annotate) do
    assemblies = [craft.assembly | Enum.map(trials, &elem(&1, 1))]
    [base | results] = Planner.trials(assemblies, components)

    Enum.zip_with(trials, results, fn {_, a}, result ->
      Map.merge(
        %{
          "budgets" => result["budgets"],
          "new_issues" => Enum.reject(result["issues"], &(&1 in base["issues"]))
        },
        annotate.(%{craft | assembly: a}, result)
      )
    end)
  end

  @body_axes [[1, 0, 0], [0, 1, 0], [0, 0, 1]]

  @doc """
  Where a newly added part goes. A reaction wheel takes the first body axis no installed wheel
  spins about, so adding wheels one at a time builds a working three-axis set; other kinds use
  their default placement.
  """
  def placement_for(candidate, parts, components) do
    case Component.placement(candidate) do
      %{"axis" => _} = default -> wheel_placement(default, parts, components)
      other -> other
    end
  end

  defp wheel_placement(default, parts, components) do
    taken =
      for p <- parts,
          c = components[p["component_id"]],
          match?(%{"axis" => _}, Component.placement(c)),
          _ <- 1..max(p["quantity"] || 1, 1),
          do: get_in(p, ["placement", "axis"]) || [1, 0, 0]

    case Enum.find(@body_axes, fn axis -> not Enum.any?(taken, &parallel?(&1, axis)) end) do
      nil -> default
      axis -> %{"axis" => axis}
    end
  end

  defp parallel?([a, b, c] = v, [x, y, z] = w) do
    norm =
      :math.sqrt(Enum.sum(Enum.map(v, &(&1 * &1)))) *
        :math.sqrt(Enum.sum(Enum.map(w, &(&1 * &1))))

    norm > 0 and abs(a * x + b * y + c * z) / norm > 0.999
  end

  defp parallel?(_, _), do: false

  def build_from_parts(%Spacecraft{assembly: nil} = craft) do
    mirror = get_in(craft.configuration, ~w(payloads illumination)) || %{}

    template =
      Enum.find(list_components(), &(&1.kind == "flat_mirror" and &1.origin == "built_in"))

    facts =
      for {key, f} <- template.record["facts"],
          is_number(mirror[key]),
          into: %{},
          do:
            {key,
             %{f | "value" => mirror[key], "source" => Intent.source("Original design mirror")}}

    r =
      template.record
      |> Map.put("facts", facts)
      |> Map.put("curation", %{
        "transcribed_by" => "Workbench team",
        "transcribed_on" => Date.to_iso8601(Date.utc_today())
      })
      |> Map.put("part", %{
        "name" => "Mirror from " <> craft.name,
        "manufacturer" => "Unknown",
        "part_number" => "Unknown"
      })

    Repo.transaction(fn ->
      with {:ok, part} <- create_component(%{"record" => r}),
           a =
             Intent.empty()
             |> put_in(~w(bus structure_mass_kg), craft.configuration["dry_mass_kg"])
             |> Map.put("parts", [
               %{"id" => "p1", "component_id" => part.id, "quantity" => 1, "placement" => nil}
             ]),
           {:ok, saved} <- save_assembly(craft, a) do
        saved
      else
        {:error, e} -> Repo.rollback(e)
      end
    end)
  end

  def build_from_parts(craft), do: {:ok, craft}

  def allocate_mass(%{assembly: nil}, _, _), do: {:error, "Build the design from parts first."}

  def allocate_mass(craft, id, kg) do
    a = craft.assembly
    c = get_component!(id)
    lines = Enum.filter(a["parts"], &(&1["component_id"] == id))
    available = a["bus"]["structure_mass_kg"]

    if c.kind == "flat_mirror" and c.origin == "team" and is_nil(c.record["facts"]["mass_kg"]) and
         is_nil(c.values["unit_mass_kg"]) and
         match?([%{"quantity" => 1}], lines) and is_number(kg) and kg > 0 and kg <= available and
         length(used_by(id)) == 1 do
      fact = %{
        "type" => "quantity",
        "property" => "mass",
        "unit" => "kg",
        "value" => kg,
        "source" => Intent.source("Allocated from structure allowance")
      }

      selection = %{
        "unit_mass_kg" => %{"fact" => "mass_kg", "unit" => "kg", "statistic" => "value"}
      }

      choices = Map.put(selections(c), Orbital.Components.Mass.model()["variant"], selection)

      Repo.transaction(fn ->
        with {:ok, _} <-
               update_component(id, %{
                 "record" => put_in(c.record, ~w(facts mass_kg), fact),
                 "selections" => choices
               }),
             {:ok, s} <-
               save_assembly(craft, put_in(a, ~w(bus structure_mass_kg), available - kg)) do
          s
        else
          {:error, e} -> Repo.rollback(e)
        end
      end)
    else
      {:error, "Allocate a positive mass within the structure allowance to one unshared mirror."}
    end
  end

  def current_asset(craft, compiled \\ nil)
  def current_asset(%Spacecraft{assembly: nil, configuration: config}, _), do: config

  def current_asset(craft, compiled),
    do: Planner.asset(craft.configuration, compiled || compile(craft))

  defp validate_assembly(%{"parts" => parts, "bus" => bus} = assembly, components)
       when is_list(parts) and is_map(bus) do
    targets = assembly["targets"] || %{}

    cond do
      not is_map(assembly["parameters"] || %{}) or
          Enum.any?(assembly["parameters"] || %{}, fn {_, p} -> not is_map(p) end) ->
        {:error, "Expected sourced design parameters."}

      not is_map(bus["thermal"] || %{}) or
          Enum.any?(parts, fn p -> not is_map(p) or not is_map(p["placement"] || %{}) end) ->
        {:error, "Expected part placements and a thermal configuration."}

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
end
