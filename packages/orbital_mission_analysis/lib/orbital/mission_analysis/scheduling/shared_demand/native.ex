defmodule Orbital.MissionAnalysis.Scheduling.SharedDemand.Native do
  @moduledoc false
  @on_load :load
  def load do
    :ok =
      :erlang.load_nif(
        :filename.join(:code.priv_dir(:orbital_mission_analysis), ~c"scheduling_v1"),
        0
      )

    # Probe the executing VM. Compilers can fold arithmetic on literals.
    inputs = [
      Integer.pow(2, 116) + Integer.pow(2, 63) + 1,
      Integer.pow(2, 65) - 2049,
      Integer.pow(2, 64) + 2049
    ]

    profile =
      case {:erlang.system_info(:wordsize), Enum.map(inputs, &float_bits/1)} do
        {8, [0x4730000000000000, 0x4400000000000000, 0x43F0000000000001]} -> :limbs64
        {8, [0x4730000000000001, 0x43FFFFFFFFFFFFFF, 0x43F0000000000001]} -> :nearest
        _ -> raise "unsupported integer conversion profile"
      end

    :persistent_term.put(__MODULE__, profile)
  end

  defp float_bits(i) do
    <<bits::64>> = <<i + 0.0::float>>
    bits
  end

  def profile, do: :persistent_term.get(__MODULE__)

  def eligible(rows, balances) do
    {_, index} = index_sites(rows)
    table = List.to_tuple(rows)
    pairs = providers(pack(rows, index), balances)

    {for({i, _} <- pairs, do: elem(table, i)),
     Map.new(pairs, fn {i, n} -> {elem(table, i)["id"], n} end)}
  end

  def joint(rows, demand, sites, gaps, balances) do
    {path, _, _, {:joint, _, score}} = search(rows, demand, sites, gaps, true, balances, [])
    {score, Enum.reverse(path)}
  end

  def route(rows, demand, sites, gaps, capacity \\ nil) do
    # A depleted group cannot extend a per-asset label. Avoid packing it
    # after validation. Joint search still considers zero-credit ties.
    if Enum.any?(rows, &(Map.fetch!(demand, &1["site"]) > 0)) do
      {budgets, later} = capacity || {nil, []}
      search(rows, demand, sites, gaps, false, budgets, later)
    else
      {[], %{}, 0, {:exact, [], 0}}
    end
  end

  defp search(rows, demand, sites, gaps, joint?, balances, later) do
    {ids, index} = index_sites(rows)
    specs = for id <- ids, do: {Map.fetch!(demand, id), sites[id]["priority"]}

    {method, bookings, trimmed, left, score} =
      propose(pack(rows, index), specs, gaps, profile() == :limbs64, joint?, balances, later)

    table = List.to_tuple(rows)
    path = Enum.map(bookings, fn {i, _} -> elem(table, i) end)
    {path, Map.new(Enum.zip(ids, left)), trimmed, {method, bookings, score}}
  end

  defp index_sites(rows) do
    ids = rows |> Enum.map(& &1["site"]) |> Enum.uniq()
    {ids, Map.new(Enum.with_index(ids))}
  end

  defp pack(rows, index) do
    for w <- rows do
      {w["id"], w["asset"], Map.fetch!(index, w["site"]), w["start_s"], w["end_s"], w[:credit],
       Map.get(w, :costs, %{})}
    end
  end

  def commit(ledger, []), do: ledger

  def commit(ledger, debits) do
    ids = debits |> Enum.map(&elem(&1, 0)) |> Enum.uniq()
    index = Map.new(Enum.with_index(ids))
    inputs = Enum.map(debits, fn {id, seconds} -> {Map.fetch!(index, id), seconds} end)
    demand = Enum.map(ids, &Map.fetch!(ledger, &1))
    left = if length(inputs) <= 32, do: debit_small(demand, inputs), else: debit(demand, inputs)
    Map.merge(ledger, Map.new(Enum.zip(ids, left)))
  end

  defp providers(_rows, _balances), do: :erlang.nif_error(:not_loaded)

  defp propose(_rows, _sites, _gaps, _limbs, _joint, _balances, _later),
    do: :erlang.nif_error(:not_loaded)

  defp debit_small(_sites, _accepted), do: :erlang.nif_error(:not_loaded)
  defp debit(_sites, _accepted), do: :erlang.nif_error(:not_loaded)
end
