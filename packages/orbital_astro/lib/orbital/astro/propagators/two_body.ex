defmodule Orbital.Astro.Propagators.TwoBody do
  @moduledoc """
  Deterministic point-mass two-body propagation.

  The default implementation uses fixed-step fourth-order Runge-Kutta
  integration. Callers can opt into deterministic step-doubling adaptation for
  event-sensitive educational studies, but the default remains fixed-step so
  repeated scenario runs keep the same numerical assumptions.
  """

  alias Orbital.Astro.Propagators.ManeuverSupport

  alias Orbital.{
    Astro.Scenario,
    Foundation.Trajectory,
    Foundation.Vector3
  }

  alias Orbital.Astro.ForceModels.Force
  alias Orbital.Astro.Propagators.Numerical.{Gravity, RK4, Samples}

  @behaviour Orbital.Astro.Propagator

  @impl Orbital.Astro.Propagator
  def id, do: "two_body"

  @default_max_step_s 60.0

  @impl Orbital.Astro.Propagator
  def capabilities do
    %{
      backend: :scalar_elixir,
      force_models: [:point_mass_two_body],
      numerical_methods: [:rk4_fixed_step, :rk4_adaptive_step_doubling],
      validation_level: :educational,
      supports_batching: false,
      supports_events: false,
      supports_maneuvers: true,
      supports_adaptive_step: true
    }
  end

  @doc """
  Propagates a scenario and returns `{:ok, trajectory}`.

  Options:

    * `:max_step_s` - maximum RK4 integration step in seconds, default 60.0
    * `:integration` - `:fixed_step` or `:adaptive_step`, default `:fixed_step`
    * `:min_step_s` - lower bound for adaptive step splitting
    * `:adaptive_position_tolerance_km` - step-doubling position tolerance
    * `:adaptive_velocity_tolerance_km_s` - step-doubling velocity tolerance
  """
  @impl Orbital.Astro.Propagator
  def propagate(%Scenario{} = scenario, opts \\ []) do
    max_step_s = Keyword.get(opts, :max_step_s, @default_max_step_s)

    with {:ok, integration} <- RK4.options(opts),
         :ok <- validate_scenario(scenario),
         :ok <- ManeuverSupport.validate_scalar_maneuvers(scenario, max_step_s) do
      do_propagate(scenario, integration)
    end
  end

  @doc """
  Propagates a scenario or raises for invalid numerical options.
  """
  def propagate!(scenario, max_step_s_or_opts \\ @default_max_step_s)

  def propagate!(%Scenario{} = scenario, opts) when is_list(opts) do
    integration =
      case RK4.options(opts) do
        {:ok, integration} -> integration
        {:error, {:invalid_option, option}} -> raise ArgumentError, "#{option} is invalid"
      end

    Samples.unwrap!(do_propagate(scenario, integration), "two-body")
  end

  def propagate!(%Scenario{} = scenario, max_step_s)
      when is_integer(max_step_s) or is_float(max_step_s) do
    unless positive_number?(max_step_s) do
      raise ArgumentError, "max_step_s must be positive seconds"
    end

    Samples.unwrap!(do_propagate(scenario, fixed_step_options(max_step_s)), "two-body")
  end

  defp do_propagate(%Scenario{} = scenario, integration) do
    rhs = Force.compile([{Gravity, Gravity.point_mass(scenario.central_body.mu_km3_s2)}])

    case Samples.collect(scenario, rhs, {RK4, integration}) do
      {:ok, states, last} ->
        {:ok, trajectory(scenario, states, integration, last.controller.stats)}

      {:error, reason, _} ->
        {:error, reason}
    end
  end

  defp trajectory(scenario, states, integration, integration_stats) do
    %Trajectory{
      scenario_id: scenario.id,
      states: states,
      assumptions:
        %{
          force_model: :point_mass_two_body,
          position_unit: :kilometer,
          velocity_unit: :kilometer_per_second,
          duration_unit: :second,
          mu_km3_s2: scenario.central_body.mu_km3_s2,
          equatorial_radius_km: scenario.central_body.equatorial_radius_km,
          frame: scenario.initial_state.frame.name,
          epoch_scale: scenario.initial_state.epoch.scale
        }
        |> Map.merge(integration_assumptions(integration, integration_stats))
        |> maybe_merge_scenario_metadata(scenario.metadata)
        |> Map.merge(ManeuverSupport.maneuver_assumptions(scenario.maneuvers))
    }
  end

  defp maybe_merge_scenario_metadata(assumptions, metadata) when metadata == %{}, do: assumptions

  defp maybe_merge_scenario_metadata(assumptions, metadata),
    do: Map.put(assumptions, :scenario_metadata, metadata)

  defp fixed_step_options(max_step_s) do
    %{
      mode: :fixed_step,
      max_step_s: max_step_s * 1.0,
      min_step_s: max_step_s * 1.0,
      stats: RK4.empty_stats(),
      position_tolerance_km: nil,
      velocity_tolerance_km_s: nil
    }
  end

  defp integration_assumptions(%{mode: :fixed_step, max_step_s: max_step_s}, _stats) do
    %{
      numerical_method: :rk4_fixed_step,
      max_step_s: max_step_s
    }
  end

  defp integration_assumptions(%{mode: :adaptive_step} = integration, stats) do
    %{
      numerical_method: :rk4_adaptive_step_doubling,
      integration_mode: :adaptive_step,
      max_step_s: integration.max_step_s,
      min_step_s: integration.min_step_s,
      adaptive_position_tolerance_km: integration.position_tolerance_km,
      adaptive_velocity_tolerance_km_s: integration.velocity_tolerance_km_s,
      adaptive_accepted_step_count: stats.accepted_step_count,
      adaptive_rejected_step_count: stats.rejected_step_count,
      adaptive_min_accepted_step_s: stats.min_accepted_step_s,
      adaptive_max_accepted_step_s: stats.max_accepted_step_s,
      adaptive_min_step_limited_count: stats.min_step_limited_count,
      adaptive_error_estimate: :step_doubling
    }
  end

  defp validate_scenario(%Scenario{} = scenario) do
    cond do
      not positive_number?(scenario.central_body.mu_km3_s2) ->
        {:error, {:invalid_scenario, :central_body_mu_km3_s2}}

      Vector3.norm(scenario.initial_state.position_km) <= 0.0 ->
        {:error, {:invalid_scenario, :initial_state_radius_km}}

      true ->
        :ok
    end
  end

  defp positive_number?(value), do: (is_integer(value) or is_float(value)) and value > 0
end
