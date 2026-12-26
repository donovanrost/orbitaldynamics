defmodule Orbital.Astro.Trajectory.Numerical do
  @moduledoc "DOP853 mission source with central gravity, optional exponential drag and third bodies."
  alias Orbital.Astro.Trajectory.Provider
  alias Orbital.Astro.Propagators.Numerical
  alias Numerical.{Gravity, DOP853}
  alias Orbital.Astro.ForceModels.{AtmosphericDrag, ThirdBody}
  alias Orbital.Astro.Environment.{AnalyticMoon, AnalyticSun, Ephemeris}
  alias Orbital.Foundation.{Epoch, Arguments}
  @behaviour Provider

  # NAIF gm_de440.tpc, BODY10_GM and BODY301_GM in km³/s².
  @gm [sun: 132_712_440_041.27942, moon: 4902.8001184575496]
  @lunar_gm [sun: @gm[:sun], earth: 398_600.43550702266]
  @doc "Gravitational parameters used for the trajectory third bodies, in km³/s²."
  def third_body_gm, do: @gm

  @impl true
  def initial_state?, do: true

  @impl true
  def evaluate(spec, %{scenario: scenario} = ctx, times) do
    Provider.fields!(spec, ~w(gravity drag third_body))
    center = scenario.central_body.name

    unless center == Map.get(ctx, :source_center, :earth),
      do: Provider.reject!(:unsupported_origin)

    if center == :moon and Map.has_key?(spec, "drag"), do: Provider.reject!(:invalid_drag)
    if scenario.maneuvers != [], do: Provider.reject!(:unsupported_maneuvers)

    degree =
      case spec["gravity"] do
        "point_mass" -> 0
        "j2" -> 2
        _ -> Provider.reject!(:unsupported_gravity)
      end

    {craft, drag} =
      case Map.fetch(spec, "drag") do
        :error ->
          {scenario.spacecraft, []}

        {:ok, %{"area_m2" => area, "coefficient" => cd} = d} when map_size(d) == 2 ->
          unless Enum.all?([area, cd], &(Arguments.finite_number?(&1) and &1 > 0)),
            do: Provider.reject!(:invalid_drag)

          {%{scenario.spacecraft | area_m2: area, drag_coefficient: cd}, [{AtmosphericDrag, []}]}

        _ ->
          Provider.reject!(:invalid_drag)
      end

    {bodies, descriptor} =
      case Map.fetch(spec, "third_body") do
        :error ->
          {[], spec}

        {:ok, %{"analytic" => names} = source}
        when center == :earth and map_size(source) == 1 and
               names in [["sun"], ["moon"], ["sun", "moon"]] ->
          start = scenario.initial_state.epoch
          span = {start, Epoch.add(start, scenario.duration_s)}

          models =
            for {name, mod} <- [sun: AnalyticSun, moon: AnalyticMoon],
                Atom.to_string(name) in names do
              h = Provider.require_ok!(mod.prepare(span, outputs: :position))
              {h, @gm[name], "gm_de440.tpc"}
            end

          sources = Enum.map(models, fn {h, _, _} -> h.provenance end)
          {[{ThirdBody, models}], Map.put(spec, "analytic_ephemerides", sources)}

        {:ok, %{"spk_base64" => bytes} = source}
        when map_size(source) == 1 and is_binary(bytes) ->
          kernel = Map.get_lazy(ctx, :source_kernel, fn -> Provider.load_spk!(bytes) end)
          start = scenario.initial_state.epoch
          span = {Epoch.add(start, -1), Epoch.add(start, scenario.duration_s + 1)}

          models =
            for {target, gm} <- if(center == :moon, do: @lunar_gm, else: @gm) do
              pos =
                Provider.require_ok!(
                  Ephemeris.prepare(kernel, target, center, span,
                    axes: :eci_j2000,
                    outputs: :position
                  )
                )

              {pos, gm, kernel.sha256}
            end

          {[{ThirdBody, models}], Map.put(spec, "third_body", %{"spk_sha256" => kernel.sha256})}

        _ ->
          Provider.reject!(:invalid_third_body)
      end

    descriptor =
      if bodies == [], do: descriptor, else: Map.put(descriptor, "gm_source", "gm_de440.tpc")

    forces = [{Gravity, [degree: degree]}] ++ drag ++ bodies

    with {:ok, traj} <-
           Numerical.propagate_at(
             %{scenario | spacecraft: craft},
             forces,
             {DOP853, [max_step_s: 120.0]},
             times
           ) do
      {:ok, traj.states,
       Map.merge(descriptor, %{
         "integrator" => "dop853",
         "max_step_s" => 120.0,
         "mass_kg" => craft.dry_mass_kg
       })}
    end
  end
end
