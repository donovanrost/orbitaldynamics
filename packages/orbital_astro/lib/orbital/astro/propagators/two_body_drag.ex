defmodule Orbital.Astro.Propagators.TwoBodyDrag do
  @moduledoc """
  Deterministic point-mass propagation with provider-backed atmospheric drag.

  This opt-in scalar propagator evaluates the validated atmospheric-drag model
  at every fixed-step RK4 stage. It is intentionally separate from the default
  two-body and J2 propagators so adding drag never changes an existing study's
  numerical behavior implicitly.
  """

  alias Orbital.Astro.ForceModels.AtmosphericDrag
  alias Orbital.Astro.Propagators.ManeuverPlan

  alias Orbital.{
    Foundation.CentralBody,
    Astro.Scenario,
    Foundation.Spacecraft,
    Foundation.StateVector,
    Foundation.Trajectory,
    Foundation.Vector3
  }

  alias Orbital.Astro.ForceModels.Force
  alias Orbital.Astro.Propagators.Numerical.{Gravity, Samples}

  @behaviour Orbital.Astro.Propagator

  @impl Orbital.Astro.Propagator
  def id, do: "two_body_drag"

  @default_max_step_s 10.0

  @impl Orbital.Astro.Propagator
  def capabilities do
    %{
      backend: :scalar_elixir,
      force_models: [:point_mass_two_body, :atmospheric_drag],
      numerical_methods: [:rk4_fixed_step],
      validation_level: :educational,
      supports_batching: false,
      supports_events: false,
      supports_maneuvers: true,
      supports_adaptive_step: false,
      supported_bodies: [:earth],
      supported_frames: [:eci_j2000],
      atmosphere_provider: :built_in_manifest_or_programmatic_option,
      manifest_support: [:exponential_reference, :nrlmsise00],
      atmosphere_models: [:exponential_reference, :nrlmsise00],
      known_limits: [
        :fixed_spacecraft_mass_area_and_drag_coefficient,
        :frozen_pole_co_rotation,
        :no_winds,
        :point_mass_gravity_without_j2_or_higher_order_terms,
        :fixed_step_only,
        :not_flight_certified
      ]
    }
  end

  @doc """
  Returns the propagator's declared model limits as artifact-facing strings.
  """
  def model_limits do
    [
      :fixed_spacecraft_mass_area_and_drag_coefficient,
      :constant_earth_rotation,
      :no_winds,
      :reference_atmosphere_not_space_weather_calibrated,
      :point_mass_gravity_without_j2_or_higher_order_terms,
      :fixed_step_only,
      :not_flight_certified
    ]
    |> Enum.map(&Atom.to_string/1)
  end

  @doc """
  Propagates one Earth/J2000 scenario with point-mass gravity and atmospheric drag.

  Options:

    * `:max_step_s` - maximum fixed RK4 step in seconds, default 10.0
    * `:atmosphere_provider` - provider module or `{module, provider_opts}` tuple
  """
  @impl Orbital.Astro.Propagator
  def propagate(scenario, opts \\ [])

  def propagate(%Scenario{} = scenario, opts) when is_list(opts) do
    with :ok <- validate_options(opts) do
      do_propagate(scenario, opts)
    end
  end

  def propagate(%Scenario{}, _opts), do: {:error, {:invalid_option, :options}}
  def propagate(_scenario, _opts), do: {:error, {:invalid_input, :scenario}}

  defp do_propagate(%Scenario{} = scenario, opts) do
    max_step_s = Keyword.get(opts, :max_step_s, @default_max_step_s)
    drag_opts = Keyword.take(opts, [:atmosphere_provider])

    with :ok <- validate_max_step(max_step_s),
         :ok <- validate_scenario(scenario),
         {:ok, plan} <- ManeuverPlan.prepare(scenario),
         {:ok, drag} <- AtmosphericDrag.prepare(drag_opts, scenario),
         {:ok, provenance} <- AtmosphericDrag.evidence(drag, scenario.initial_state),
         {:ok, states} <- propagate_samples(scenario, max_step_s * 1.0, drag, plan) do
      {:ok, trajectory(scenario, states, max_step_s * 1.0, provenance, plan)}
    end
  end

  defp propagate_samples(scenario, max_step, drag, plan) do
    forces = [
      {Gravity, Gravity.point_mass(scenario.central_body.mu_km3_s2)},
      {AtmosphericDrag, drag}
    ]

    rhs =
      if scenario.maneuvers == [] do
        Force.compile(forces)
      else
        {:ok, rhs} =
          Orbital.Astro.Propagators.BurnDynamics.mass_dynamics(forces, [], fn fs, _ ->
            {:ok, Force.compile(fs), nil}
          end)

        rhs
      end

    rhs = Orbital.Astro.Propagators.Numerical.KnownBreaks.attach(rhs, [{AtmosphericDrag, drag}])

    case Samples.collect(scenario, rhs, Samples.fixed(max_step), plan) do
      {:ok, states, _} -> {:ok, states}
      {:error, reason, _} -> {:error, reason}
    end
  end

  defp trajectory(scenario, states, max_step_s, provenance, plan) do
    %Trajectory{
      scenario_id: scenario.id,
      states: states,
      assumptions:
        %{
          backend: :scalar_elixir,
          force_model: :point_mass_two_body_atmospheric_drag,
          force_models: [:point_mass_two_body, :atmospheric_drag],
          numerical_method: :rk4_fixed_step,
          max_step_s: max_step_s,
          position_unit: :kilometer,
          velocity_unit: :kilometer_per_second,
          acceleration_unit: :kilometer_per_second_squared,
          duration_unit: :second,
          mu_km3_s2: scenario.central_body.mu_km3_s2,
          equatorial_radius_km: scenario.central_body.equatorial_radius_km,
          frame: scenario.initial_state.frame.name,
          epoch_scale: scenario.initial_state.epoch.scale,
          atmosphere_provider_id: provenance.atmosphere_provider_id,
          atmosphere_provider_model: provenance.atmosphere_provider_model,
          earth_rotation_provider_id: provenance.earth_rotation_provider_id,
          earth_rotation_model: provenance.earth_rotation_model,
          earth_rotation_rate_rad_s: provenance.earth_rotation_rate_rad_s,
          spacecraft_mass_kg: provenance.spacecraft_mass_kg,
          drag_area_m2: provenance.drag_area_m2,
          drag_coefficient: provenance.drag_coefficient,
          model_limits:
            if(provenance.earth_rotation_model == "frozen_body_pole",
              do: Enum.map(capabilities().known_limits, &Atom.to_string/1),
              else: model_limits()
            )
        }
        |> Map.merge(
          if provenance.earth_rotation_model == "frozen_body_pole",
            do: %{atmosphere: provenance.atmosphere_density_product["provenance"]},
            else: %{}
        )
        |> maybe_merge_scenario_metadata(scenario.metadata)
        |> Map.merge(ManeuverPlan.maneuver_assumptions(plan))
    }
  end

  defp validate_options(opts) do
    if Keyword.keyword?(opts) do
      case Keyword.keys(opts) -- [:max_step_s, :atmosphere_provider] do
        [] -> :ok
        [unsupported | _rest] -> {:error, {:invalid_option, unsupported}}
      end
    else
      {:error, {:invalid_option, :options}}
    end
  end

  defp validate_max_step(value),
    do: if(positive_number?(value), do: :ok, else: {:error, {:invalid_option, :max_step_s}})

  defp validate_scenario(%Scenario{} = scenario) do
    cond do
      not match?(%CentralBody{}, scenario.central_body) ->
        {:error, {:invalid_scenario, :central_body}}

      not match?(%Spacecraft{}, scenario.spacecraft) ->
        {:error, {:invalid_scenario, :spacecraft}}

      not match?(%StateVector{}, scenario.initial_state) ->
        {:error, {:invalid_scenario, :initial_state}}

      not positive_number?(scenario.central_body.mu_km3_s2) ->
        {:error, {:invalid_scenario, :central_body_mu_km3_s2}}

      not positive_number?(scenario.central_body.equatorial_radius_km) ->
        {:error, {:invalid_scenario, :equatorial_radius_km}}

      scenario.central_body.name != :earth ->
        {:error, {:unsupported_scenario, :central_body}}

      not non_negative_number?(scenario.duration_s) ->
        {:error, {:invalid_scenario, :duration_s}}

      not positive_number?(scenario.output_step_s) ->
        {:error, {:invalid_scenario, :output_step_s}}

      not Vector3.valid?(scenario.initial_state.position_km) ->
        {:error, {:invalid_scenario, :initial_state_position_km}}

      Vector3.norm(scenario.initial_state.position_km) <= 0.0 ->
        {:error, {:invalid_scenario, :initial_state_radius_km}}

      true ->
        :ok
    end
  end

  defp maybe_merge_scenario_metadata(assumptions, metadata) when metadata == %{}, do: assumptions

  defp maybe_merge_scenario_metadata(assumptions, metadata),
    do: Map.put(assumptions, :scenario_metadata, metadata)

  defp positive_number?(value), do: (is_integer(value) or is_float(value)) and value > 0

  defp non_negative_number?(value),
    do: (is_integer(value) or is_float(value)) and value >= 0
end
