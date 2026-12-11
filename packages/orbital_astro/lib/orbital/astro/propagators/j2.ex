defmodule Orbital.Astro.Propagators.J2 do
  @moduledoc """
  Deterministic Earth J2 propagation.

  This propagator applies point-mass gravity plus the oblateness perturbation
  from the central body's `j2` and `equatorial_radius_km` values.
  """

  alias Orbital.Astro.Propagators.ManeuverSupport

  alias Orbital.{
    Astro.Scenario,
    Foundation.StateVector,
    Foundation.Trajectory,
    Foundation.Vector3
  }

  alias Orbital.Astro.ForceModels.Force
  alias Orbital.Astro.Propagators.Numerical.{Gravity, RK4, Samples}

  @behaviour Orbital.Astro.Propagator

  @impl Orbital.Astro.Propagator
  def id, do: "j2"

  @default_max_step_s 60.0

  @impl Orbital.Astro.Propagator
  def capabilities do
    %{
      backend: :scalar_elixir,
      force_models: [:point_mass_two_body, :j2],
      numerical_methods: [:rk4_fixed_step],
      validation_level: :educational,
      supports_batching: false,
      supports_events: false,
      supports_maneuvers: true
    }
  end

  @impl Orbital.Astro.Propagator
  def propagate(%Scenario{} = scenario, opts \\ []) do
    max_step_s = Keyword.get(opts, :max_step_s, @default_max_step_s)

    with :ok <- validate_max_step(max_step_s),
         :ok <- validate_scenario(scenario),
         :ok <- ManeuverSupport.validate_scalar_maneuvers(scenario, max_step_s) do
      trajectory(scenario, max_step_s)
    end
  end

  def propagate!(scenario, max_step_s_or_opts \\ @default_max_step_s)

  def propagate!(%Scenario{} = scenario, opts) when is_list(opts) do
    max_step_s = Keyword.get(opts, :max_step_s, @default_max_step_s)
    propagate!(scenario, max_step_s)
  end

  def propagate!(%Scenario{} = scenario, max_step_s)
      when is_integer(max_step_s) or is_float(max_step_s) do
    unless positive_number?(max_step_s),
      do: raise(ArgumentError, "max_step_s must be positive seconds")

    Samples.unwrap!(trajectory(scenario, max_step_s), "J2")
  end

  defp trajectory(scenario, max_step_s) do
    with {:ok, states, assumptions} <- collect_samples(scenario, max_step_s, :list),
         do:
           {:ok, %Trajectory{scenario_id: scenario.id, states: states, assumptions: assumptions}}
  end

  @doc "Consume ordered J2 samples in one pass on the same integration mesh as propagate/2."
  def propagate_into(%Scenario{} = scenario, opts, consume) when is_function(consume, 1) do
    step = Keyword.get(opts, :max_step_s, @default_max_step_s)

    with :ok <- validate_max_step(step),
         :ok <- validate_scenario(scenario),
         :ok <- ManeuverSupport.validate_scalar_maneuvers(scenario, step) do
      collect_samples(scenario, step, consume)
    end
  end

  @doc "Advance a single unforced coast from an anchor using the trajectory integrator's RK4 mesh."
  def coast(%StateVector{} = state, %Orbital.Foundation.CentralBody{} = body, seconds, max_step)
      when is_number(seconds) and seconds >= 0 do
    unless Orbital.Foundation.Frame.compatible_with_central_body?(state.frame, body),
      do: raise(ArgumentError, "initial_state frame center must match central_body")

    with :ok <- validate_max_step(max_step),
         :ok <- validate_initial_state(state, body) do
      y = {state.epoch.seconds_since_j2000, state.position_km, state.velocity_km_s}

      with {:ok, {t, r, v}, _} <-
             RK4.advance(
               dynamics(body),
               %{mode: :fixed_step, max_step_s: max_step},
               y,
               seconds * 1.0
             ) do
        {:ok,
         %{
           state
           | epoch: %{state.epoch | seconds_since_j2000: t},
             position_km: r,
             velocity_km_s: v
         }}
      end
    end
  end

  defp collect_samples(scenario, max_step_s, consume) do
    rhs = dynamics(scenario.central_body)
    integrator = Samples.fixed(max_step_s)

    result =
      if consume == :list do
        case Samples.collect(scenario, rhs, integrator) do
          {:ok, states, _} -> {:ok, states}
          {:error, reason, _} -> {:error, reason}
        end
      else
        {:ok, consume.(Samples.stream(scenario, rhs, integrator, "J2"))}
      end

    with {:ok, states} <- result, do: {:ok, states, assumptions(scenario, max_step_s)}
  end

  defp assumptions(scenario, max_step_s) do
    %{
      force_model: :earth_j2,
      numerical_method: :rk4_fixed_step,
      max_step_s: max_step_s * 1.0,
      position_unit: :kilometer,
      velocity_unit: :kilometer_per_second,
      duration_unit: :second,
      mu_km3_s2: scenario.central_body.mu_km3_s2,
      equatorial_radius_km: scenario.central_body.equatorial_radius_km,
      j2: scenario.central_body.j2,
      frame: scenario.initial_state.frame.name,
      epoch_scale: scenario.initial_state.epoch.scale
    }
    |> maybe_merge_scenario_metadata(scenario.metadata)
    |> Map.merge(ManeuverSupport.maneuver_assumptions(scenario.maneuvers))
  end

  def acceleration(position_km, mu_km3_s2, equatorial_radius_km, j2) do
    position_km
    |> acceleration_components(mu_km3_s2, equatorial_radius_km, j2)
    |> Map.fetch!(:total_acceleration_km_s2)
  end

  @doc """
  Returns the point-mass, J2, and summed acceleration vectors.

  This is the same component calculation used by J2 propagation. It exists so
  combined force models can compose the declared vectors without reimplementing
  or sequentially propagating the J2 path.
  """
  def acceleration_components(position_km, mu_km3_s2, equatorial_radius_km, j2) do
    Gravity.components(position_km, mu_km3_s2, equatorial_radius_km, j2)
  end

  defp dynamics(body),
    do:
      Force.compile([
        {Gravity, Gravity.zonal_j2(body.mu_km3_s2, body.equatorial_radius_km, body.j2)}
      ])

  defp maybe_merge_scenario_metadata(assumptions, metadata) when metadata == %{}, do: assumptions

  defp maybe_merge_scenario_metadata(assumptions, metadata),
    do: Map.put(assumptions, :scenario_metadata, metadata)

  defp validate_max_step(value),
    do: if(positive_number?(value), do: :ok, else: {:error, {:invalid_option, :max_step_s}})

  defp validate_scenario(%Scenario{} = scenario),
    do: validate_initial_state(scenario.initial_state, scenario.central_body)

  defp validate_initial_state(state, body) do
    cond do
      not positive_number?(body.mu_km3_s2) ->
        {:error, {:invalid_scenario, :central_body_mu_km3_s2}}

      not positive_number?(body.equatorial_radius_km) ->
        {:error, {:invalid_scenario, :equatorial_radius_km}}

      not non_negative_number?(body.j2) ->
        {:error, {:invalid_scenario, :j2}}

      body.name != :earth ->
        {:error, {:unsupported_scenario, :central_body}}

      Vector3.norm(state.position_km) <= 0.0 ->
        {:error, {:invalid_scenario, :initial_state_radius_km}}

      true ->
        :ok
    end
  end

  defp positive_number?(value), do: (is_integer(value) or is_float(value)) and value > 0
  defp non_negative_number?(value), do: (is_integer(value) or is_float(value)) and value >= 0
end
