# Run from orbital_bench with mix run dev/data_budget.exs. The worker holds
# inputs and result while a second process samples its BEAM process memory.
days = 7
craft = 50

events =
  for day <- 0..(days - 1), {kind, n} <- [{"generation", 40}, {"offer", 15}], i <- 0..(n - 1) do
    a = day * 86400 + i * div(86400, n)
    id = "#{kind}-#{day}-#{i}"

    row = %{
      "kind" => kind,
      "timing" => "interval",
      "starts_at_s" => a,
      "ends_at_s" => a + 60,
      "evidence" => id
    }

    if kind == "offer",
      do: Map.merge(row, %{"contact_id" => id, "amount" => 16000, "playback_cap" => 16000}),
      else: Map.merge(row, %{"source_id" => id, "amount" => 4000})
  end

contacts =
  for %{"contact_id" => id} <- events,
      do: %{"contact_id" => id, "capacity_kind" => "declared_rate"}

assets =
  Map.new(1..craft, fn id ->
    {"sat-#{id}",
     %{
       "coverage" => "supported",
       "starts_at_s" => 0,
       "ends_at_s" => days * 86400,
       "capacity_bit" => 4.0e9,
       "initial_lots" => [],
       "contacts" => contacts,
       "ledger" => events
     }}
  end)

parent = self()

{pid, ref} =
  spawn_monitor(fn ->
    {us, budget} = :timer.tc(fn -> Orbital.DataStorage.budget(assets) end)

    pairs =
      Enum.sum(
        for {_, s} <- budget["spacecraft"],
            {_, c} <- s["contacts"],
            do: map_size(c["by_source_bit"])
      )

    send(parent, {:result, us, pairs})

    receive do
      :done -> :ok
    end
  end)

peak = fn measure, previous ->
  current =
    case Process.info(pid, :memory) do
      {:memory, n} -> n
      _ -> 0
    end

  peak = max(previous, current)

  receive do
    {:result, us, pairs} -> {us, pairs, peak}
    {:DOWN, ^ref, _, _, reason} -> raise "budget benchmark failed: #{inspect(reason)}"
  after
    2 -> measure.(measure, peak)
  end
end

{us, pairs, bytes} = peak.(peak, 0)
send(pid, :done)
rows = craft * length(events)
edges = events |> Enum.flat_map(&[&1["starts_at_s"], &1["ends_at_s"]]) |> Enum.uniq() |> length()

{_, delay_pieces} = Orbital.DataStorage.Ledger.reduce(assets["sat-1"])

IO.inspect(%{
  spacecraft: craft,
  days: days,
  rows: rows,
  unique_events: craft * edges,
  source_contact_pairs: pairs,
  delay_pieces: craft * length(delay_pieces),
  total_ms: us / 1000,
  us_per_row: us / rows,
  sampled_peak_worker_mib: bytes / 1_048_576
})
