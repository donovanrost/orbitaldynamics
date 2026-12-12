defmodule Orbital.Astro.Propagators.Numerical.DOP853 do
  @moduledoc """
  Adaptive Dormand–Prince 8(5,3) Cartesian integration with seventh-order
  dense output. See the numerical propagation guide for tolerance units.
  """
  alias Orbital.Astro.Propagators.ManeuverSupport
  alias Orbital.Astro.Propagators.Numerical.DOP853.Kernel
  alias Orbital.Foundation.Vector3

  @behaviour Orbital.Astro.Propagators.Numerical.Stepper

  @defaults %{
    abs_position_km: 1.0e-6,
    abs_velocity_km_s: 1.0e-9,
    rel: 1.0e-12,
    min_step_s: 1.0e-6,
    max_step_s: 300.0,
    max_steps: 1_000_000,
    initial_step_s: nil,
    retain_steps: 0,
    locate_contacts: true
  }

  def id, do: "dop853"

  @impl true
  def prepare(opts) do
    if is_list(opts) and Keyword.keyword?(opts) and
         Keyword.keys(opts) -- [:contact_epochs_s | Map.keys(@defaults)] == [] do
      settings = Map.merge(@defaults, Map.new(opts))

      if valid?(settings) do
        {:ok,
         %{
           settings: settings,
           stats: %{
             accepted: 0,
             rejected: 0,
             stage_rhs: 0,
             dense_rhs: 0,
             initial_rhs: 0,
             min_h: nil,
             max_h: nil
           }
         }}
      else
        {:error, :invalid_integrator}
      end
    else
      {:error, :invalid_integrator}
    end
  end

  defp valid?(s) do
    is_boolean(s.locate_contacts) and valid_contacts?(Map.get(s, :contact_epochs_s, [])) and
      Enum.all?(
        [s.abs_position_km, s.abs_velocity_km_s, s.min_step_s, s.max_step_s],
        &(is_number(&1) and &1 > 0)
      ) and
      is_number(s.rel) and s.rel >= 0 and s.min_step_s <= s.max_step_s and
      (is_nil(s.initial_step_s) or (is_number(s.initial_step_s) and s.initial_step_s > 0)) and
      is_integer(s.max_steps) and s.max_steps > 0 and is_integer(s.retain_steps) and
      s.retain_steps >= 0
  end

  defp valid_contacts?(times) when is_list(times) do
    Enum.count_until(times, 100_001) <= 100_000 and
      Enum.all?(times, &Orbital.Foundation.Arguments.finite_number?/1) and
      Enum.chunk_every(times, 2, 1, :discard) |> Enum.all?(fn [a, b] -> a < b end)
  end

  defp valid_contacts?(_), do: false

  @impl true
  def validate_fleet(%{settings: %{retain_steps: 0}}), do: :ok
  def validate_fleet(_), do: {:error, {:unsupported_output, :dense_ephemeris}}

  @impl true
  def init(cursor, scenario) do
    s = cursor.state

    Map.merge(cursor, %{
      origin: s.epoch.seconds_since_j2000,
      duration: scenario.duration_s,
      node: 0.0,
      y: {s.position_km, s.velocity_km_s},
      first: nil,
      switch_values: nil,
      contact_stops:
        for(
          t <- Map.get(cursor.controller.settings, :contact_epochs_s, []),
          offset = t - s.epoch.seconds_since_j2000,
          offset > 0 and offset < scenario.duration_s,
          do: offset
        ),
      proposal: nil,
      segment: nil,
      retained: [],
      jumps: []
    })
  end

  @impl true
  def sample(cursor, target, {rhs, switches}) do
    with {:ok, c} <- sample(Map.put(cursor, :switches, switches), target, rhs),
         do: {:ok, Map.delete(c, :switches)}
  end

  def sample(cursor, target, rhs) do
    with {:ok, c} <- cover(cursor, target, rhs) do
      pair = if c.node == target, do: c.y, else: interpolate(c.segment, target)

      {r, v} = Kernel.primary(pair)
      c = put_columns(c, pair)

      state = %{
        c.state
        | position_km: r,
          velocity_km_s: v,
          epoch: %{c.state.epoch | seconds_since_j2000: c.origin + target}
      }

      {:ok, %{c | state: state, elapsed_s: target, index: c.index + 1}}
    end
  catch
    {:dop853_force, error} -> error
  end

  defp put_columns(c, {[_ | rs], [_ | vs]}), do: Map.put(c, :columns, {rs, vs})
  defp put_columns(c, _), do: c
  defp post_burn({[r | rs], [_ | vs]}, velocity), do: {[r | rs], [velocity | vs]}
  defp post_burn({r, _}, velocity), do: {r, velocity}

  @impl true
  def interpolate({start, stop, poly}, time),
    do: Kernel.evaluate(poly, (time - start) / (stop - start))

  defp cover(%{burns: [{bt, _} | _]} = c, target, rhs) when bt <= target and bt <= c.node do
    {r, v} = Kernel.primary(c.y)

    {state, remaining} =
      ManeuverSupport.apply_due_burns(%{c.state | position_km: r, velocity_km_s: v}, bt, c.burns)

    y = post_burn(c.y, state.velocity_km_s)

    jumps =
      if c.controller.settings.retain_steps > 0,
        do: [{c.node, {c.y, y}} | c.jumps],
        else: c.jumps

    cover(
      %{c | burns: remaining, y: y, first: nil, jumps: jumps},
      target,
      rhs
    )
  end

  defp cover(%{contact_stops: [epoch | rest], node: node} = c, target, rhs) when epoch <= node do
    cover(%{c | contact_stops: rest}, target, rhs)
  end

  defp cover(c, target, _) when c.node >= target, do: {:ok, c}

  defp cover(c, target, rhs) do
    stop =
      case c.burns do
        [{bt, _} | _] -> min(bt, c.duration)
        [] -> c.duration
      end

    stop =
      case c.contact_stops do
        [contact | _] -> min(stop, contact)
        [] -> stop
      end

    with {:ok, c} <- start_step(c, rhs, stop - c.node),
         {:ok, c} <- attempt(c, rhs, stop, target, false),
         do: cover(c, target, rhs)
  end

  defp start_step(%{first: nil} = c, rhs, remaining) do
    t = c.origin + c.node
    k = Kernel.derivative(rhs, t, c.y)
    opts = c.controller.settings
    c = count(c, :initial_rhs, 1)

    if h = c.proposal || opts.initial_step_s do
      {:ok, %{c | first: k, proposal: min(opts.max_step_s, max(opts.min_step_s, h))}}
    else
      scales = Kernel.scales(c.y, c.y, opts)
      d0 = :math.sqrt(Kernel.norm2(c.y, scales) / 6)
      d1 = :math.sqrt(Kernel.norm2(k, scales) / 6)
      h0 = if min(d0, d1) < 1.0e-5, do: 1.0e-6, else: 0.01 * d0 / d1
      h0 = min(remaining, min(opts.max_step_s, h0))
      {v, a} = Kernel.primary(k)
      {v1, a1} = Kernel.primary(Kernel.derivative(rhs, t + h0, Kernel.shift(c.y, k, h0)))

      d2 =
        :math.sqrt(Kernel.norm2({Vector3.subtract(v1, v), Vector3.subtract(a1, a)}, scales) / 6) /
          h0

      derivative = max(d1, d2)

      h1 =
        if derivative <= 1.0e-15,
          do: max(1.0e-6, h0 * 0.001),
          else: :math.pow(0.01 / derivative, 1 / 8)

      c = count(c, :initial_rhs, 1)

      {:ok,
       %{c | first: k, proposal: max(opts.min_step_s, min(opts.max_step_s, min(100 * h0, h1)))}}
    end
  end

  defp start_step(c, _, _), do: {:ok, c}

  defp attempt(c, rhs, stop, target, retrying) do
    opts = c.controller.settings
    stats = c.controller.stats
    remaining = stop - c.node
    # Land directly when rounding would leave an unrepresentable final sliver.
    h =
      if c.origin + (c.node + 1.01 * c.proposal) >= c.origin + stop,
        do: remaining,
        else: c.proposal

    endpoint = if h == remaining, do: stop, else: c.node + h

    cond do
      stats.accepted + stats.rejected >= opts.max_steps ->
        {:error, :max_steps_exceeded}

      c.origin + endpoint <= c.origin + c.node or (h < opts.min_step_s and h < remaining) ->
        {:error, :step_size_underflow}

      true ->
        {next, ks, err} = Kernel.trial(rhs, c.origin + c.node, c.y, h, c.first, opts)
        factor = if err == 0, do: 6.0, else: max(1 / 3, min(6.0, 0.9 * :math.pow(err, -1 / 8)))

        if err <= 1 do
          first = Kernel.derivative(rhs, c.origin + endpoint, next)

          stages = Tuple.insert_at(ks, tuple_size(ks), first)

          case switching_step(c, rhs, next, h, endpoint, stages) do
            {:contact, root} ->
              # Re-integrate up to the root. Interpolating a step across the kink alone
              # would retain its force quadrature error.
              c = count(c, :stage_rhs, 12) |> count(:dense_rhs, 3)
              attempt(%{c | proposal: root - c.node}, rhs, root, target, false)

            {:continue, values, extra_dense} ->
              c = if extra_dense > 0, do: count(c, :dense_rhs, extra_dense), else: c
              c = %{c | switch_values: values}

              with {:ok, segment, retained} <-
                     segment(
                       c,
                       rhs,
                       next,
                       stages,
                       h,
                       endpoint,
                       target
                     ) do
                stats = c.controller.stats

                stats = %{
                  stats
                  | accepted: stats.accepted + 1,
                    stage_rhs: stats.stage_rhs + 12,
                    dense_rhs: stats.dense_rhs + if(segment, do: 3, else: 0),
                    min_h: min(stats.min_h || h, h),
                    max_h: max(stats.max_h || h, h)
                }

                growth = if retrying, do: min(1.0, factor), else: factor

                {:ok,
                 %{
                   c
                   | controller: %{c.controller | stats: stats},
                     segment: segment,
                     retained: retained,
                     node: endpoint,
                     y: next,
                     first: first,
                     proposal: max(opts.min_step_s, min(opts.max_step_s, h * growth))
                 }}
              end
          end
        else
          if h <= opts.min_step_s do
            {:error, :step_size_underflow}
          else
            stats = %{stats | rejected: stats.rejected + 1, stage_rhs: stats.stage_rhs + 11}
            c = %{c | controller: %{c.controller | stats: stats}}
            attempt(%{c | proposal: max(opts.min_step_s, h * factor)}, rhs, stop, target, true)
          end
        end
    end
  end

  defp switching_step(%{switches: switches} = c, rhs, next, h, endpoint, stages) do
    at = fn offset, y ->
      {r, _} = Kernel.primary(y)

      Enum.flat_map(switches, fn {module, model} ->
        case module.switching_margins(model, c.origin + offset, r) do
          {:ok, margins} -> margins
          {:error, _} = error -> throw({:dop853_force, error})
        end
      end)
    end

    before = c.switch_values || at.(c.node, c.y)
    after_step = at.(endpoint, next)

    candidates =
      for {{left, right}, i} <- Enum.with_index(Enum.zip(before, after_step)),
          {branch, mode, lo, hi} <- switching_candidates(left, right),
          do: {i, branch, mode, lo, hi}

    if candidates == [] do
      {:continue, after_step, 0}
    else
      poly = Kernel.dense(rhs, c.origin + c.node, c.y, h, next, stages)
      controls = %{root_tolerance_s: 1.0e-6, root_max_iterations: 64}

      roots =
        for {i, branch, mode, left, right} <- candidates,
            f = fn t ->
              y = Kernel.evaluate(poly, (t - c.node) / h)
              value = Enum.at(at.(t, y), i)
              {:ok, if(is_tuple(value), do: elem(value, branch), else: value)}
            end,
            bracket <- switching_bracket(mode, f, c.node, endpoint, right) do
          case Orbital.Foundation.BracketedRoot.solve(f, {c.node, left}, bracket, controls) do
            {:ok, _, _, root, _, _, _} -> root
            error -> throw({:dop853_force, error})
          end
        end

      case Enum.filter(roots, &(&1 > c.node + 1.0e-5 and &1 < endpoint - 1.0e-5)) do
        [] -> {:continue, after_step, 3}
        roots -> {:contact, Enum.min(roots)}
      end
    end
  end

  defp switching_step(_, _, _, _, _, _), do: {:continue, nil, 0}

  defp switching_candidates(left, right) when is_tuple(left) do
    Enum.flat_map(0..2, fn j ->
      a = elem(left, j)
      b = elem(right, j)

      cond do
        a * b < 0 ->
          [{j, :crossing, a, b}]

        j > 0 and a > 0 and b > 0 and min(elem(left, 0), elem(right, 0)) <= 0 and
          max(elem(left, 3 - j), elem(right, 3 - j)) > 0 and
            (a <= elem(left, 3 - j) or b <= elem(right, 3 - j)) ->
          [{j, :interior, a, b}]

        true ->
          []
      end
    end)
  end

  defp switching_candidates(a, b) when a * b < 0, do: [{nil, :crossing, a, b}]
  defp switching_candidates(_, _), do: []

  defp switching_bracket(:crossing, _, _, stop, g), do: [{stop, g}]

  defp switching_bracket(:interior, f, start, stop, _) do
    at = fn t -> with {:ok, g} <- f.(t), do: {:ok, {g, t}} end

    case Orbital.Foundation.BracketedRoot.interior_minimum(at, start, stop) do
      {:ok, {g, t}} when g < 0 -> [{t, g}]
      {:ok, _} -> []
      error -> throw({:dop853_force, error})
    end
  end

  defp segment(c, rhs, next, ks, h, endpoint, target) do
    limit = c.controller.settings.retain_steps

    cond do
      limit > 0 and c.controller.stats.accepted >= limit ->
        {:error, :retained_step_limit}

      limit == 0 and target >= endpoint ->
        {:ok, nil, []}

      true ->
        poly = Kernel.dense(rhs, c.origin + c.node, c.y, h, next, ks)
        segment = {c.node, endpoint, poly}
        retained = if limit > 0, do: [segment | c.retained], else: []
        {:ok, segment, retained}
    end
  end

  defp count(c, key, n), do: update_in(c.controller.stats[key], &(&1 + n))
end
