defmodule Orbital.Conjunction.Avoidance.Search do
  @moduledoc false
  alias Orbital.Conjunction.Avoidance.{Sensitivity, Verify}

  def pass?({:pc, limit}, p), do: p.pc <= limit
  def pass?({:miss_km, limit}, p), do: p.miss_km >= limit

  def run(c, epoch, dir) do
    row = %{burn_s: epoch.time, direction: dir, surface: [], evaluations: 0}

    cond do
      pass?(c.threshold, c.baseline) ->
        status =
          if elem(c.threshold, 0) == :pc and c.baseline.evidence.review_reasons != [],
            do: :review,
            else: :already_clear

        {Map.merge(row, %{status: status, pass: c.baseline, evidence: c.baseline.evidence}),
         c.primary}

      reason = Verify.conflict(c, epoch.time, epoch.time) ->
        {Map.merge(row, %{status: :excluded, reason: reason}), nil}

      true ->
        ray = Sensitivity.ray(c, epoch, dir)
        surface = Enum.map(c.grid_m_s, &Sensitivity.evaluate(ray, &1))

        grid =
          Enum.take_while(
            surface,
            &(Verify.fuel(c, &1.dv_m_s) <= c.scenario.spacecraft.propellant_mass_kg)
          )

        search(c, epoch, dir, ray, %{row | surface: surface}, grid)
    end
  end

  defp search(_, _, _, _, row, []),
    do: {Map.merge(row, %{status: :infeasible, reason: :propellant_limit}), nil}

  defp search(c, epoch, dir, ray, row, grid) do
    low = hd(grid).dv_m_s
    high = List.last(grid).dv_m_s
    {before, after_grid} = Enum.split_while(grid, &(not pass?(c.threshold, &1)))

    estimate =
      case {List.last(before), after_grid} do
        {nil, [p | _]} -> p.dv_m_s
        {_, []} -> nil
        {a, [b | _]} -> linear(ray, c.threshold, a.dv_m_s, b.dv_m_s, 24)
      end

    row = Map.put(row, :linear_dv_m_s, estimate)

    trial = fn s, n ->
      if n >= c.max_trials, do: throw({:stop, :budget, n})

      try do
        Verify.trial(c, epoch, dir, s, elem(c.window_s, 1))
      catch
        {:trade, reason} -> throw({:stop, inspect(reason), n + 1})
      end
    end

    try do
      first = estimate || high
      {fail, {point, e, arc}, count} = bracket(c.threshold, trial, low, high, first, nil, nil, 0)
      evidence = Verify.evidence(c, e)
      review = elem(c.threshold, 0) == :pc and evidence.review_reasons != []

      status =
        cond do
          review -> :review
          fail == nil -> :lower_bound_feasible
          true -> :feasible
        end

      s = point.dv_m_s

      arc = Verify.extend(c, arc, s)

      result =
        Map.merge(row, %{
          status: status,
          pass: point,
          fail: fail,
          evaluations: count,
          linear_at_pass: Sensitivity.evaluate(ray, s),
          evidence: evidence,
          impacts: Verify.impacts(c, arc),
          propellant_kg: Verify.fuel(c, s),
          finite: Verify.finite(c, epoch, dir, s, e)
        })

      {result, arc}
    catch
      {:stop, :no_verified_crossing, count} ->
        reason = if high < List.last(c.grid_m_s), do: :propellant_limit, else: :domain_exhausted
        {Map.merge(row, %{status: :infeasible, reason: reason, evaluations: count}), nil}

      {:stop, reason, count} ->
        {Map.merge(row, %{status: :unresolved, reason: reason, evaluations: count}), nil}
    end
  end

  defp linear(_, _, _, b, 0), do: b

  defp linear(ray, threshold, a, b, n) do
    m = (a + b) / 2

    if pass?(threshold, Sensitivity.evaluate(ray, m)),
      do: linear(ray, threshold, a, m, n - 1),
      else: linear(ray, threshold, m, b, n - 1)
  end

  # Expand around the linear root, then preserve actual fail/pass endpoints.
  defp bracket(threshold, trial, low, high, s, fail, pass, n) do
    {p, _, _} = current = trial.(s, n)
    {fail, pass} = if pass?(threshold, p), do: {fail, current}, else: {p, pass}
    tol = max(1.0e-8, s * 0.0008)
    step = tol * 2 ** min(n, 40)

    cond do
      pass != nil and elem(pass, 0).dv_m_s == low ->
        {nil, pass, n + 1}

      is_nil(pass) and s >= high ->
        throw({:stop, :no_verified_crossing, n + 1})

      is_nil(pass) ->
        bracket(threshold, trial, low, high, min(high, s + step), fail, nil, n + 1)

      is_nil(fail) ->
        bracket(threshold, trial, low, high, max(low, s - step), nil, pass, n + 1)

      elem(pass, 0).dv_m_s - fail.dv_m_s <= tol ->
        {fail, pass, n + 1}

      true ->
        bracket(
          threshold,
          trial,
          low,
          high,
          (fail.dv_m_s + elem(pass, 0).dv_m_s) / 2,
          fail,
          pass,
          n + 1
        )
    end
  end
end
