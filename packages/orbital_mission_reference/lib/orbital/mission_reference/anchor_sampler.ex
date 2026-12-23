defmodule Orbital.MissionReference.AnchorSampler do
  @moduledoc """
  Evaluates times from fixed Cartesian anchors, without advancing the anchors.

  Queries use local zonal RK4 or cubic Hermite interpolation. Changing query cadence therefore does not
  change the main integration mesh. This is an Earth reference-adapter utility;
  the generic refinement API accepts any caller-owned state sampler.
  """
  alias Orbital.Foundation.Epoch
  alias Orbital.Astro.Propagators.J2

  @cache_key {__MODULE__, :sampled_states}
  @max_cached_states 4096

  @doc false
  def with_state_cache(run) when is_function(run, 0) do
    previous = Process.put(@cache_key, %{})
    previous_table = Process.delete({__MODULE__, :replay_table})

    try do
      run.()
    after
      if previous_table,
        do: Process.put({__MODULE__, :replay_table}, previous_table),
        else: Process.delete({__MODULE__, :replay_table})

      if previous == nil, do: Process.delete(@cache_key), else: Process.put(@cache_key, previous)
    end
  end

  def new!(assets, body, anchor_step_s) do
    {sampler, _subset} = projectable!(assets, body, anchor_step_s)
    sampler
  end

  @doc false
  def projectable!(assets, body, anchor_step_s, stored \\ %{}) do
    Orbital.Foundation.Arguments.positive!(anchor_step_s, "anchor_step_s")

    stored = Orbital.MissionReference.TrajectoryBlocks.with_tables(assets, stored)

    tables =
      Map.new(assets, fn asset ->
        if table = Map.get(stored, asset.id) do
          first = Orbital.MissionAnalysis.Asset.Source.first_epoch(asset)
          last = Orbital.MissionAnalysis.Asset.Source.last_epoch(asset)
          {asset.id, {table, Epoch.to_seconds(first), Epoch.to_seconds(last)}}
        else
          states = asset.trajectory.states

          unless is_list(states) and length(states) >= 2,
            do: raise(ArgumentError, "at least two anchors required")

          first = Epoch.to_seconds(hd(states).epoch)
          last = List.last(states)

          unless length(states) >= 2 and
                   Enum.chunk_every(states, 2, 1, :discard)
                   |> Enum.all?(fn [a, b] ->
                     dt = Epoch.diff(b.epoch, a.epoch)
                     dt > 0 and dt <= anchor_step_s + 1.0e-6
                   end) and
                   Enum.with_index(states)
                   |> Enum.all?(fn {s, i} ->
                     s == last or
                       abs(Epoch.to_seconds(s.epoch) - first - i * anchor_step_s) < 1.0e-6
                   end),
                 do:
                   raise(
                     ArgumentError,
                     "sampler requires ordered uniform anchors with at most a shorter final interval"
                   )

          {asset.id, {List.to_tuple(states), first, Epoch.to_seconds(List.last(states).epoch)}}
        end
      end)

    {sampler(tables, body, anchor_step_s),
     fn
       {:portable, ids} ->
         {projected, _tables} = portable_sampler(tables, ids, body, anchor_step_s)
         projected

       {:portable_with_tables, ids} ->
         portable_sampler(tables, ids, body, anchor_step_s)

       ids ->
         sampler(project_tables(tables, ids), body, anchor_step_s)
     end}
  end

  defp project_tables(tables, ids) do
    Map.new(Map.take(tables, ids), fn {id, {table, first, last}} ->
      {id, {resolve(table), first, last}}
    end)
  end

  defp resolve(fetch) when is_function(fetch, 0) do
    key = {__MODULE__, :replay_table}

    case Process.get(key) do
      {^fetch, table} ->
        table

      _ ->
        table = fetch.()
        Process.put(key, {fetch, table})
        table
    end
  end

  defp resolve(table), do: table

  defp portable_sampler(tables, ids, body, step) do
    {entries, packed} =
      Enum.map_reduce(project_tables(tables, ids), %{}, fn
        {id, {%Orbital.MissionReference.TrajectoryBlocks{} = table, a, b}}, packed ->
          copy = Orbital.MissionReference.TrajectoryBlocks.portable(table)
          {{id, {copy, a, b}}, Map.put(packed, id, copy)}

        entry, packed ->
          {entry, packed}
      end)

    {sampler(Map.new(entries), body, step), packed}
  end

  defp sampler(tables, body, anchor_step_s) do
    # The identity binds each entry to these exact anchors, body and integration step.
    id = make_ref()

    fn asset, t ->
      case Process.get(@cache_key) do
        nil ->
          sample(tables, body, anchor_step_s, asset.id, t)

        states ->
          key = {id, asset.id, t}

          case Map.fetch(states, key) do
            {:ok, state} ->
              {:ok, state}

            :error ->
              with {:ok, state} <- sample(tables, body, anchor_step_s, asset.id, t) do
                states = if map_size(states) >= @max_cached_states, do: %{}, else: states
                Process.put(@cache_key, Map.put(states, key, state))
                {:ok, state}
              end
          end
      end
    end
  end

  defp sample(tables, body, anchor_step_s, asset_id, t) do
    {states, start, stop} = Map.fetch!(tables, asset_id)

    states = resolve(states)

    if t < start or t > stop do
      {:error, :state_sampler_outside_coverage}
    else
      index = min(trunc(:math.floor((t - start) / anchor_step_s)), size(states) - 1)
      index = locate(states, index, t)
      anchor = at(states, index)
      delta = t - Epoch.to_seconds(anchor.epoch)

      cond do
        delta == 0 ->
          {:ok, anchor}

        delta < 0 ->
          {:error, :state_sampler_anchor_mismatch}

        match?(%Orbital.MissionReference.TrajectoryBlocks{reconstruction: {:cubic, _}}, states) ->
          next = at(states, index + 1)
          h = Epoch.to_seconds(next.epoch) - Epoch.to_seconds(anchor.epoch)

          {:ok,
           Orbital.Astro.Trajectory.Hermite.sample(
             anchor,
             next,
             delta,
             h,
             Epoch.new!(t, anchor.epoch.scale)
           )}

        true ->
          with {:ok, state} <- J2.coast(anchor, body, delta, anchor_step_s) do
            {:ok, %{state | epoch: Epoch.new!(t, anchor.epoch.scale)}}
          end
      end
    end
  end

  defp size(states) when is_tuple(states), do: tuple_size(states)
  defp size(table), do: table.size
  defp at(states, index) when is_tuple(states), do: elem(states, index)
  defp at(table, index), do: Orbital.MissionReference.TrajectoryBlocks.fetch(table, index)

  defp time_at(states, i) when is_tuple(states), do: Epoch.to_seconds(elem(states, i).epoch)
  defp time_at(table, i), do: Orbital.MissionReference.TrajectoryBlocks.scheduling_time(table, i)

  defp locate(states, i, t) do
    cond do
      i > 0 and time_at(states, i) > t ->
        locate(states, i - 1, t)

      i < size(states) - 1 and time_at(states, i + 1) <= t ->
        locate(states, i + 1, t)

      true ->
        i
    end
  end
end
