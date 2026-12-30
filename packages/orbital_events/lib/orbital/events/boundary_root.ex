defmodule Orbital.Events.BoundaryRoot do
  @moduledoc false

  alias Orbital.Foundation.Arguments
  alias Orbital.Events.Hermite
  alias Orbital.Astro.Propagators.Numerical.DenseEphemeris

  def options(opts, linear_model) do
    tolerance = Keyword.get(opts, :root_tolerance_s, 1.0e-6)
    limit = Keyword.get(opts, :root_max_iterations, 64)
    mode = Keyword.get(opts, :boundary_refinement, :bracketed_root)

    cond do
      mode in [:linear_sample_crossing, linear_model] ->
        {:ok, :linear}

      mode != :bracketed_root ->
        {:error, {:unsupported_boundary_refinement, mode}}

      not Arguments.finite_number?(tolerance) or tolerance <= 0 ->
        {:error, {:invalid_option, :root_tolerance_s}}

      not is_integer(limit) or limit not in 1..100 ->
        {:error, {:invalid_option, :root_max_iterations}}

      true ->
        {:ok, %{mode: mode, root_tolerance_s: tolerance, root_max_iterations: limit}}
    end
  end

  # Retained step polynomials are runtime state, outside the serialized assumptions.
  def validate_assumptions(
        %{
          dense_ephemeris:
            %DenseEphemeris{
              stepper: Orbital.Astro.Propagators.Numerical.DOP853,
              jumps: jumps,
              final: %Orbital.Foundation.StateVector{},
              origin: origin,
              duration: duration
            } = dense
        } = assumptions,
        validate
      )
      when is_map(jumps) and is_number(origin) and
             is_number(duration) and duration > 0 do
    if DenseEphemeris.step_count(dense) > 0 do
      assumptions = Map.put(assumptions, :dense_ephemeris, :retained_dop853)
      with {:ok, assumptions} <- numerical_metadata(assumptions), do: validate.(assumptions)
    else
      {:error, {:invalid_trajectory, :dense_ephemeris}}
    end
  end

  def validate_assumptions(%{dense_ephemeris: _}, _),
    do: {:error, {:invalid_trajectory, :dense_ephemeris}}

  def validate_assumptions(assumptions, validate) do
    with {:ok, metadata} <- numerical_metadata(assumptions), do: validate.(metadata)
  end

  defp numerical_metadata(
         %{descriptor: descriptor, integrator: {mod, opts}} =
           metadata
       )
       when mod in [
              Orbital.Astro.Propagators.Numerical.DOP853,
              Orbital.Astro.Propagators.Numerical.RK4
            ] do
    with :ok <- Orbital.Astro.Propagators.Numerical.validate_descriptor(descriptor),
         true <- Keyword.keyword?(opts) and length(opts) <= 64 do
      {:ok, %{metadata | descriptor: :numerical_trajectory, integrator: Map.new(opts)}}
    else
      _ -> {:error, {:invalid_trajectory, :assumptions}}
    end
  end

  defp numerical_metadata(metadata), do: {:ok, metadata}

  def interpolation(nil), do: :cubic_hermite_state
  def interpolation(%DenseEphemeris{}), do: :dop853_dense_output

  def solve(a, b, ga, gb, dense, evaluate, model, controls) do
    start = Orbital.Foundation.Epoch.to_seconds(a.epoch)
    stop = Orbital.Foundation.Epoch.to_seconds(b.epoch)
    duration = stop - start

    at = fn t ->
      state = state_at(a, b, dense, t)

      case state do
        {:ok, s} -> evaluate.(s)
        {:unknown, reason} -> {:error, reason}
        error -> error
      end
    end

    with :ok <- compatible_pair(a, b),
         true <- duration > 0,
         {:ok, {left, gl}, {right, gr}, t, value, iterations, evaluations} <-
           refine(at, {start, ga}, {stop, gb}, controls, a.epoch) do
      width = right - left

      {:ok,
       %{
         epoch: Orbital.Foundation.Epoch.new!(t, a.epoch.scale),
         interpolation: interpolation(dense),
         interpolation_fraction: (t - start) / duration,
         assumptions: %{
           event_timing_policy: :sampled_state_bracketed_root_refinement,
           interpolation: interpolation(dense),
           refinement_model: model,
           confidence: :bounded_root_in_interpolated_state,
           root_solver: :chandrupatla,
           root_solved: true,
           convergence:
             cond do
               evaluations == 0 -> :exact_sample
               width == 0 -> :exact_interpolated_root
               true -> :time_bracket
             end,
           root_iterations: iterations,
           root_function_evaluations: evaluations,
           root_estimate_margin: value,
           root_bracket_before_epoch_s: left,
           root_bracket_after_epoch_s: right,
           root_bracket_before_margin: gl,
           root_bracket_after_margin: gr,
           before_epoch_s: start,
           after_epoch_s: stop,
           input_event_time_bracket_s: duration,
           event_time_tolerance_s: max(t - left, right - t),
           event_time_bracket_s: width,
           root_max_iterations: controls.root_max_iterations,
           requested_root_tolerance_s: controls.root_tolerance_s
         }
       }}
    else
      false -> {:error, :non_increasing_state_epochs}
      error -> error
    end
  end

  defp refine(_, _, _, %{roots: roots}, epoch) do
    {t, _, {left, right}, _, {gl, gr}, value, {iterations, evaluations}} =
      Map.fetch!(roots, epoch)

    {:ok, {left, gl}, {right, gr}, t, value, iterations, evaluations}
  end

  defp refine(at, a, b, controls, _), do: chandrupatla(at, a, b, controls)

  def state_at(_a, _b, %DenseEphemeris{} = dense, t), do: DenseEphemeris.at(dense, t)

  def state_at(a, b, nil, t) do
    start = Orbital.Foundation.Epoch.to_seconds(a.epoch)
    duration = Orbital.Foundation.Epoch.to_seconds(b.epoch) - start

    {:ok,
     Hermite.at_fraction(
       a,
       b,
       duration,
       (t - start) / duration,
       Orbital.Foundation.Epoch.new!(t, a.epoch.scale)
     )}
  end

  defp compatible_pair(a, b) do
    cond do
      a.epoch.scale != b.epoch.scale ->
        {:error, :incompatible_epoch_scales}

      not Orbital.Foundation.Frame.compatible?(a.frame, b.frame) ->
        {:error, :incompatible_state_frames}

      true ->
        :ok
    end
  end

  defdelegate chandrupatla(f, a, b, controls), to: Orbital.Foundation.BracketedRoot, as: :solve

  # Historical access evidence uses fraction bisection and a half-width stopping rule.
  def bisection(evaluate, before_margin, after_margin, duration_s, refinement) do
    left = {0.0, before_margin}
    right = {1.0, after_margin}

    cond do
      before_margin == 0 -> {:ok, bisection_result(left, left, left, 0, 2, :exact_sample)}
      after_margin == 0 -> {:ok, bisection_result(right, right, right, 0, 2, :exact_sample)}
      true -> bisect(evaluate, left, right, duration_s, refinement, 0)
    end
  end

  defp bisect(evaluate, {lo, g_lo} = left, {hi, _} = right, duration, controls, iterations) do
    half_width = (hi - lo) * duration / 2.0
    mid = (lo + hi) / 2.0

    cond do
      half_width <= controls.root_tolerance_s ->
        with {:ok, g} <- evaluate.(mid) do
          {:ok,
           bisection_result(left, right, {mid, g}, iterations, iterations + 3, :time_bracket)}
        end

      iterations >= controls.root_max_iterations ->
        {:error,
         {:root_refinement_not_converged,
          %{
            root_iterations: iterations,
            root_max_iterations: controls.root_max_iterations,
            requested_root_tolerance_s: controls.root_tolerance_s,
            remaining_event_time_bracket_s: half_width * 2.0
          }}}

      true ->
        with {:ok, g} <- evaluate.(mid) do
          sample = {mid, g}

          cond do
            g == 0 ->
              {:ok,
               bisection_result(
                 sample,
                 sample,
                 sample,
                 iterations + 1,
                 iterations + 3,
                 :exact_interpolated_root
               )}

            same_sign?(g_lo, g) ->
              bisect(evaluate, sample, right, duration, controls, iterations + 1)

            true ->
              bisect(evaluate, left, sample, duration, controls, iterations + 1)
          end
        end
    end
  end

  defp bisection_result(
         {lo, g_lo},
         {hi, g_hi},
         {fraction, margin},
         iterations,
         evaluations,
         convergence
       ) do
    %{
      fraction: fraction,
      margin_deg: margin,
      before_fraction: lo,
      after_fraction: hi,
      before_margin_deg: g_lo,
      after_margin_deg: g_hi,
      iterations: iterations,
      function_evaluations: evaluations,
      convergence: convergence
    }
  end

  defp same_sign?(left, right) do
    (left < 0.0 and right < 0.0) or (left > 0.0 and right > 0.0)
  end
end
