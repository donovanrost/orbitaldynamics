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
          dense_ephemeris: %DenseEphemeris{
            stepper: Orbital.Astro.Propagators.Numerical.DOP853,
            segments: segments,
            jumps: jumps,
            final: %Orbital.Foundation.StateVector{},
            origin: origin,
            duration: duration
          }
        } = assumptions,
        validate
      )
      when is_tuple(segments) and tuple_size(segments) > 0 and is_map(jumps) and is_number(origin) and
             is_number(duration) and duration > 0 do
    assumptions = Map.put(assumptions, :dense_ephemeris, :retained_dop853)
    with {:ok, assumptions} <- numerical_metadata(assumptions), do: validate.(assumptions)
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
    start = a.epoch.seconds_since_j2000
    stop = b.epoch.seconds_since_j2000
    duration = stop - start

    at = fn t ->
      state =
        if dense do
          DenseEphemeris.at(dense, t)
        else
          {:ok,
           Hermite.at_fraction(a, b, duration, (t - start) / duration, %{
             a.epoch
             | seconds_since_j2000: t
           })}
        end

      case state do
        {:ok, s} -> evaluate.(s)
        {:unknown, reason} -> {:error, reason}
        error -> error
      end
    end

    with :ok <- compatible_pair(a, b),
         true <- duration > 0,
         {:ok, {left, gl}, {right, gr}, t, value, iterations, evaluations} <-
           chandrupatla(at, {start, ga}, {stop, gb}, controls) do
      width = right - left

      {:ok,
       %{
         epoch: %{a.epoch | seconds_since_j2000: t},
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

  def chandrupatla(f, {x, gx} = a, {y, gy} = b, controls) do
    cond do
      gx == 0 -> {:ok, a, a, x, gx, 0, 0}
      gy == 0 -> {:ok, b, b, y, gy, 0, 0}
      same_sign?(gx, gy) -> {:error, :not_bracketed}
      true -> iterate(f, a, b, 0.5, controls, 0)
    end
  end

  defp iterate(f, {x, gx} = a, {y, _gy} = b, fraction, controls, n) do
    width = abs(y - x)
    midpoint = x + (y - x) / 2

    cond do
      midpoint == x or midpoint == y ->
        {:error, :root_epoch_resolution_insufficient}

      width <= controls.root_tolerance_s ->
        with {:ok, value} <- f.(midpoint) do
          {left, right} = if x < y, do: {a, b}, else: {b, a}
          {:ok, left, right, midpoint, value, n, n + 1}
        end

      n >= controls.root_max_iterations ->
        {:error,
         {:root_refinement_not_converged,
          %{root_iterations: n, remaining_event_time_bracket_s: width}}}

      true ->
        minimum = min(0.5, controls.root_tolerance_s / (2 * width))
        t = x + (y - x) * max(minimum, min(1 - minimum, fraction))
        trial = if t == x or t == y, do: midpoint, else: t

        with {:ok, value} <- f.(trial) do
          if value == 0 do
            point = {trial, value}
            {:ok, point, point, trial, value, n + 1, n + 1}
          else
            {opposite, discarded} = if same_sign?(value, gx), do: {b, a}, else: {a, b}
            next = iqi_fraction({trial, value}, opposite, discarded)
            iterate(f, {trial, value}, opposite, next, controls, n + 1)
          end
        end
    end
  end

  # Chandrupatla's normalized admissibility test selects inverse quadratic
  # interpolation only when its trial lies safely within the new bracket.
  defp iqi_fraction({x, g}, {y, h}, {z, k}) when h != k and g != k do
    xi = (x - y) / (z - y)
    phi = (g - h) / (k - h)

    if xi > 0 and xi < 1 and phi > 1 - :math.sqrt(1 - xi) and phi < :math.sqrt(xi) do
      g / (g - h) * k / (k - h) + (z - x) / (y - x) * g / (g - k) * h / (h - k)
    else
      0.5
    end
  end

  defp iqi_fraction(_, _, _), do: 0.5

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
