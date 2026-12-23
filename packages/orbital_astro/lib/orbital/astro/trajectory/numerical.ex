defmodule Orbital.Astro.Trajectory.Numerical do
  @moduledoc "DOP853 mission source with central gravity, optional exponential drag and third bodies."
  alias Orbital.Astro.Trajectory.Provider
  alias Orbital.Astro.Propagators.Numerical
  alias Numerical.{Gravity, DOP853}
  alias Orbital.Astro.ForceModels.{AtmosphericDrag, ThirdBody}
  alias Orbital.Astro.Environment.{AnalyticSun, Ephemeris}
  alias Orbital.Foundation.{Epoch, Arguments}
  @behaviour Provider

  @impl true
  def initial_state?, do: true

  @impl true
  def evaluate(spec, %{scenario: scenario}, times) do
    Provider.fields!(spec, ~w(gravity drag third_body))
    if scenario.central_body.name != :earth, do: Provider.reject!(:unsupported_origin)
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

        {:ok, "analytic_sun"} ->
          {[{ThirdBody, [{%AnalyticSun{}, 132_712_440_041.9394, "analytic_sun"}]}], spec}

        {:ok, %{"spk_base64" => bytes} = source}
        when map_size(source) == 1 and is_binary(bytes) ->
          data =
            case Base.decode64(bytes) do
              {:ok, data} -> data
              _ -> Provider.reject!(:invalid_spk)
            end

          kernel = Provider.require_ok!(Ephemeris.load({:binary, data}))
          start = scenario.initial_state.epoch
          span = {Epoch.add(start, -1), Epoch.add(start, scenario.duration_s + 1)}

          models =
            for {target, gm} <- [sun: 132_712_440_041.9394, moon: 4902.800118] do
              pos =
                Provider.require_ok!(
                  Ephemeris.prepare(kernel, target, :earth, span,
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
