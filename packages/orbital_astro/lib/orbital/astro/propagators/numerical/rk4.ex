defmodule Orbital.Astro.Propagators.Numerical.RK4 do
  @moduledoc "Cartesian fourth-order Runge–Kutta with optional adaptive step doubling."
  alias Orbital.Foundation.Vector3
  @behaviour Orbital.Astro.Propagators.Numerical.Integrator
  @time_epsilon_s 1.0e-12

  def id, do: "rk4"

  @impl true
  def advance(rhs, %{mode: :fixed_step, max_step_s: max_step} = options, state, duration) do
    with {_, _, _} = next <- fixed(rhs, state, duration, max_step), do: {:ok, next, options}
  end

  def advance(rhs, %{mode: :adaptive_step} = options, state, duration) do
    adaptive(rhs, options, state, duration, min(duration, options.max_step_s))
  end

  defp fixed(_, state, remaining, _) when remaining <= @time_epsilon_s, do: state

  defp fixed(rhs, state, remaining, max_step) do
    h = min(remaining, max_step)

    with :ok <- can_advance(remaining, h),
         {_, _, _} = next <- step(rhs, state, h),
         do: fixed(rhs, next, remaining - h, max_step)
  end

  defp adaptive(_, options, state, remaining, _) when remaining <= @time_epsilon_s,
    do: {:ok, state, options}

  defp adaptive(rhs, options, state, remaining, proposed) do
    h = min(remaining, proposed)

    with :ok <- can_advance(remaining, h),
         {_, full_r, full_v} <- step(rhs, state, h),
         {_, _, _} = middle <- step(rhs, state, h / 2.0),
         {_, half_r, half_v} = candidate <- step(rhs, middle, h / 2.0) do
      er = state_error(half_r, full_r)
      ev = state_error(half_v, full_v)
      acceptable = er <= options.position_tolerance_km and ev <= options.velocity_tolerance_km_s
      at_min = h <= options.min_step_s + @time_epsilon_s

      if acceptable or at_min do
        stats =
          options.stats
          |> record_accepted_step(h)
          |> record_min_step_limited(at_min and not acceptable)

        small =
          er <= options.position_tolerance_km / 16.0 and
            ev <= options.velocity_tolerance_km_s / 16.0

        next_h = if small, do: min(options.max_step_s, h * 2.0), else: h
        adaptive(rhs, %{options | stats: stats}, candidate, remaining - h, next_h)
      else
        adaptive(
          rhs,
          %{options | stats: record_rejected_step(options.stats)},
          state,
          remaining,
          max(options.min_step_s, h / 2.0)
        )
      end
    end
  end

  defp can_advance(remaining, h) do
    if remaining - h < remaining, do: :ok, else: {:error, :step_below_time_resolution}
  end

  defp step(rhs, {t, r, v}, h) do
    half = h / 2.0

    with a1 when is_list(a1) or tuple_size(a1) == 3 <- rhs.(t, r, v),
         v2 = add_scaled(v, a1, half),
         a2 when is_list(a2) or tuple_size(a2) == 3 <- rhs.(t + half, add_scaled(r, v, half), v2),
         v3 = add_scaled(v, a2, half),
         a3 when is_list(a3) or tuple_size(a3) == 3 <- rhs.(t + half, add_scaled(r, v2, half), v3),
         v4 = add_scaled(v, a3, h),
         a4 when is_list(a4) or tuple_size(a4) == 3 <- rhs.(t + h, add_scaled(r, v3, h), v4) do
      scale = h / 6.0
      {t + h, finish(r, v, v2, v3, v4, scale), finish(v, a1, a2, a3, a4, scale)}
    end
  end

  defp state_error([a | _], [b | _]), do: state_error(a, b)
  defp state_error(a, b), do: Vector3.norm(Vector3.subtract(a, b))
  defp add_scaled(xs, ds, h) when is_list(xs), do: Enum.zip_with(xs, ds, &add_scaled(&1, &2, h))
  defp add_scaled({x, y, z}, {dx, dy, dz}, h), do: {x + dx * h, y + dy * h, z + dz * h}

  defp finish([x | xs], [a | as], [b | bs], [c | cs], [d | ds], h),
    do: [finish(x, a, b, c, d, h) | finish(xs, as, bs, cs, ds, h)]

  defp finish([], [], [], [], [], _), do: []

  defp finish({x, y, z}, {ax, ay, az}, {bx, by, bz}, {cx, cy, cz}, {dx, dy, dz}, h) do
    {x + (ax + bx * 2.0 + cx * 2.0 + dx) * h, y + (ay + by * 2.0 + cy * 2.0 + dy) * h,
     z + (az + bz * 2.0 + cz * 2.0 + dz) * h}
  end

  def empty_stats do
    %{
      accepted_step_count: 0,
      rejected_step_count: 0,
      min_accepted_step_s: nil,
      max_accepted_step_s: nil,
      min_step_limited_count: 0
    }
  end

  defp record_accepted_step(stats, step_s) do
    %{
      stats
      | accepted_step_count: stats.accepted_step_count + 1,
        min_accepted_step_s: min_number(stats.min_accepted_step_s, step_s),
        max_accepted_step_s: max_number(stats.max_accepted_step_s, step_s)
    }
  end

  defp record_rejected_step(stats),
    do: %{stats | rejected_step_count: stats.rejected_step_count + 1}

  defp record_min_step_limited(stats, true),
    do: %{stats | min_step_limited_count: stats.min_step_limited_count + 1}

  defp record_min_step_limited(stats, false), do: stats

  defp min_number(nil, value), do: value
  defp min_number(value, nil), do: value
  defp min_number(left, right), do: min(left, right)

  defp max_number(nil, value), do: value
  defp max_number(value, nil), do: value
  defp max_number(left, right), do: max(left, right)

  @impl true
  def prepare(opts) when is_list(opts) do
    if Keyword.keyword?(opts), do: options(opts), else: {:error, :invalid_integrator}
  end

  def prepare(_), do: {:error, :invalid_integrator}

  def options(opts) do
    max_step_s = Keyword.get(opts, :max_step_s, 60.0)
    mode = Keyword.get(opts, :integration, :fixed_step)

    with :ok <- validate_max_step(max_step_s),
         {:ok, mode} <- normalize_integration_mode(mode),
         {:ok, min_step_s} <- min_step_s(opts, max_step_s),
         {:ok, position_tolerance_km} <-
           positive_option(
             opts,
             :adaptive_position_tolerance_km,
             1.0e-3
           ),
         {:ok, velocity_tolerance_km_s} <-
           positive_option(
             opts,
             :adaptive_velocity_tolerance_km_s,
             1.0e-6
           ) do
      {:ok,
       %{
         mode: mode,
         stats: empty_stats(),
         max_step_s: max_step_s * 1.0,
         min_step_s: min_step_s,
         position_tolerance_km: position_tolerance_km,
         velocity_tolerance_km_s: velocity_tolerance_km_s
       }}
    end
  end

  defp normalize_integration_mode(mode) when mode in [:fixed_step, "fixed_step"],
    do: {:ok, :fixed_step}

  defp normalize_integration_mode(mode) when mode in [:adaptive_step, "adaptive_step"],
    do: {:ok, :adaptive_step}

  defp normalize_integration_mode(_mode), do: {:error, {:invalid_option, :integration}}

  defp min_step_s(opts, max_step_s) do
    min_step_s = Keyword.get(opts, :min_step_s, max_step_s / 1024.0)

    cond do
      not positive_number?(min_step_s) ->
        {:error, {:invalid_option, :min_step_s}}

      min_step_s > max_step_s ->
        {:error, {:invalid_option, :min_step_s}}

      true ->
        {:ok, min_step_s * 1.0}
    end
  end

  defp positive_option(opts, key, default) do
    value = Keyword.get(opts, key, default)

    if positive_number?(value) do
      {:ok, value * 1.0}
    else
      {:error, {:invalid_option, key}}
    end
  end

  defp validate_max_step(value) do
    if positive_number?(value), do: :ok, else: {:error, {:invalid_option, :max_step_s}}
  end

  defp positive_number?(v), do: is_number(v) and v > 0
end
