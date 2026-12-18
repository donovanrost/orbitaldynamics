defmodule Orbital.MissionAnalysis.Path.Batch do
  @moduledoc """
  Optional compact path evaluator for the interior of a constant mode section.
  The scalar runner owns both endpoints and all published witnesses. A backend
  must decline when it cannot reproduce the sampler, scene or rule semantics.
  """
  alias Orbital.MissionAnalysis.Budget

  @callback prepare(map(), struct(), map(), map(), number(), number()) ::
              {:ok, term(), [String.t()]} | :scalar
  @callback check(
              term(),
              :reference | :native,
              float(),
              float(),
              pos_integer(),
              {non_neg_integer(), non_neg_integer()}
            ) ::
              :supported | {:issue, non_neg_integer()}

  # Cap the epoch magnitude and require that moving the grid origin to a
  # chunk boundary never loses any of its fractional bits.
  def regular?(a, b, step) do
    a < b and step >= 0.25 and step <= 5 and step * 4 == trunc(step * 4) and
      a >= 0 and b < 1_073_741_824 and a * 8_388_608 == trunc(a * 8_388_608) and
      b * 8_388_608 == trunc(b * 8_388_608)
  end

  # The left endpoint has already established the owner and phase proofs.
  def interior(
        %{
          path_source: {sampler, %{path_batch: {backend, engine}} = refinement},
          path_section: %{"kind" => "hold"} = phase,
          path: %{policy: %{compact_replay: true}},
          phase_checks: %{owner: owner}
        } = cache,
        asset,
        mode,
        state_at,
        start,
        stop,
        step,
        ticks
      )
      when sampler === state_at and owner === phase and ticks >= 32 do
    with true <- regular?(start, stop, step),
         true <-
           is_nil(phase["source_phase"]) and
             phase["angular_velocity_inertial_deg_s"] == [0, 0, 0] and
             phase["angular_acceleration_inertial_deg_s2"] == [0, 0, 0],
         account when not is_nil(account) <- Budget.batch_account(),
         {:ok, prepared, [_ | _] = ids} <-
           backend.prepare(refinement, asset, mode, cache, start, stop) do
      batch = %{
        backend: backend,
        engine: engine,
        prepared: prepared,
        ids: ids,
        cost: length(ids),
        start: start,
        step: step,
        ticks: ticks,
        account: account,
        asset: asset.id,
        key: {backend, sampler, phase["quaternion_wxyz"], mode, start, ids}
      }

      prior = get_in(cache.path.values, [asset.id, :hold_grid])

      case reuse(prior, batch) do
        {1, last, 1} when last >= ticks ->
          Budget.count_stage(cache.path_stage <> "_repeated", ticks * batch.cost)
          {:ok, cache}

        range ->
          chunks(batch, 1, 64, cache, range, 1)
      end
    else
      _ -> :scalar
    end
  end

  def interior(_, _, _, _, _, _, _, _), do: :scalar

  # Only the previous supported range in this asset partition is retained.
  # Both adjacent transitions independently establish phase ownership, proofs
  # and backend eligibility. A full coarser hit preserves the finer grid.
  defp reuse({key, step, first, last}, %{key: key, step: requested}) do
    cond do
      rem(trunc(requested * 4), trunc(step * 4)) == 0 ->
        ratio = trunc(requested / step)
        {div(first + ratio - 1, ratio), div(last, ratio), 1}

      rem(trunc(step * 4), trunc(requested * 4)) == 0 ->
        stride = trunc(step / requested)
        {first * stride, last * stride, stride}

      true ->
        nil
    end
  end

  defp reuse(_, _), do: nil

  defp generation(%{policy: %{max_cached_results: nil}}), do: 0
  defp generation(path), do: div(max(0, path.insertions - 1), path.policy.max_cached_results)

  defp remember(cache, batch, first, last) do
    if first <= last do
      grid = {batch.key, batch.step, first, last}

      update_in(cache.path.values, fn values ->
        Map.update(values, batch.asset, %{hold_grid: grid}, &Map.put(&1, :hold_grid, grid))
      end)
    else
      cache
    end
  end

  defp chunks(%{ticks: ticks} = batch, index, _, cache, _, first) when index > ticks,
    do: {:ok, remember(cache, batch, first, ticks)}

  defp chunks(batch, index, size, cache, prior, first) do
    path = cache.path
    cost = batch.cost
    limit = path.policy.max_cached_results
    count = min(size, batch.ticks - index + 1)
    # Stop at a rotation before trusting more hits from the old grid.
    room = if limit, do: limit - rem(path.insertions, limit), else: count * cost
    {count, skip} = window(prior, index, count)
    # A leading hit survives until the first insertion, even at the cap.
    {count, skip} =
      if prior && elem(skip, 1) != 1 && limit &&
           (room < cost or (room == limit and path.insertions > 0)) do
        if hits(skip, 1) == 1, do: {1, skip}, else: {count, {0, 0}}
      else
        {count, skip}
      end

    wanted = count - hits(skip, count)
    available = div(path.policy.max_evaluations - path.evaluations, cost)

    n =
      Budget.reserve_ticks(
        batch.account,
        min(wanted, min(max(1, div(room, cost)), available)),
        cost
      )

    cond do
      wanted == 0 ->
        Budget.count_stage(cache.path_stage <> "_skipped", count * cost)
        chunks(batch, index + count, size, cache, prior, first)

      n == 0 ->
        # The unreserved tail begins at the first miss, after any leading hit.
        leading = hits(skip, 1)
        if leading > 0, do: Budget.count_stage(cache.path_stage <> "_skipped", cost)
        {:resume, index + leading, cache}

      true ->
        count = if n == wanted, do: count, else: prefix(skip, n)
        run(batch, index, count, size, cache, prior, first, skip, n)
    end
  end

  # A window contains either no hits or a regular stride of them.
  defp window({a, b, stride}, i, n) when i <= b do
    if i < a,
      do: {min(n, a - i), {0, 0}},
      else: {min(n, b - i + 1), {Integer.mod(-i, stride), stride}}
  end

  defp window(_, _, n), do: {n, {0, 0}}

  defp hits({_, 0}, _), do: 0
  defp hits({offset, stride}, n), do: div(n + stride - 1 - offset, stride)
  defp prefix({_, 0}, n), do: n
  defp prefix({offset, _}, n) when n <= offset, do: n
  defp prefix({offset, stride}, n), do: n + 1 + div(n - offset - 1, stride - 1)

  defp run(batch, index, count, size, cache, prior, first, skip, reserved) do
    result =
      batch.backend.check(
        batch.prepared,
        batch.engine,
        batch.start + index * batch.step,
        batch.step,
        count,
        skip
      )

    tested =
      case result do
        :supported -> count
        {:issue, i} when is_integer(i) and i >= 0 and i < count -> i + 1
      end

    skipped = hits(skip, tested)
    used = tested - skipped
    if reserved > used, do: Budget.release_suffix(batch.account, (reserved - used) * batch.cost)
    Budget.count_stage(cache.path_stage <> "_" <> Atom.to_string(batch.engine), used)
    Budget.count_stage("path_#{batch.engine}_decisions", used * batch.cost)
    if skipped > 0, do: Budget.count_stage(cache.path_stage <> "_skipped", skipped * batch.cost)

    # A flagged tick is paid but only the scalar visitor can cache its rows.
    stored = (used - if(result == :supported, do: 0, else: 1)) * batch.cost
    path = cache.path

    next = %{
      path
      | evaluations: path.evaluations + used * batch.cost,
        insertions: path.insertions + stored
    }

    last = index + tested - 1

    {next, prior, first} =
      if generation(next) != generation(path) do
        Budget.count_stage(cache.path_stage <> "_rotations")
        resident = next.insertions - generation(next) * path.policy.max_cached_results
        {%{next | values: %{}}, nil, index + div(stored - resident + batch.cost - 1, batch.cost)}
      else
        {next, prior, first}
      end

    cache = %{cache | path: next}

    case result do
      :supported ->
        chunks(batch, last + 1, min(512, size * 2), cache, prior, first)

      {:issue, _} ->
        Budget.count_stage(cache.path_stage <> "_flags")
        Budget.count_stage(cache.path_stage <> "_released", (reserved - used) * batch.cost)
        next = remember(cache, batch, first, last - 1)
        {:resume, last, Map.put(next, :prepaid, {batch.start + last * batch.step, batch.ids})}
    end
  end
end
