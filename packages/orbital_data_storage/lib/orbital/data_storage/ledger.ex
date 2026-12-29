defmodule Orbital.DataStorage.Ledger do
  @moduledoc false
  alias Orbital.DataStorage.Native

  @errors %{
    invalid_input: "invalid ledger input",
    integer_overflow: "ledger integer outside signed 128-bit range",
    overlap: "overlapping playback allocations",
    invalid_source: "invalid source kind",
    conflicting_source: "conflicting source classifications",
    delivery: "delivery exceeds admitted inventory",
    capacity_mismatch: "FIFO capacity differs from recorder",
    empty_mismatch: "FIFO inventory remains in empty recorder"
  }

  def reduce(assets) do
    {metadata, inputs} =
      Enum.map_reduce(Enum.sort(assets), [], fn {id, asset}, acc ->
        try do
          ensure!(is_binary(id) and id != "", "missing spacecraft identity")

          case asset["coverage"] do
            "supported" ->
              {input, keys} = prepare(asset)
              {{id, keys}, [input | acc]}

            "indeterminate" ->
              ensure!(
                is_list(asset["reasons"]) and asset["reasons"] != [],
                "missing coverage reasons"
              )

              {{id, nil}, acc}

            _ ->
              raise ArgumentError, "invalid coverage"
          end
        rescue
          error ->
            # An earlier ledger can fail during reduction before this validation error.
            if acc != [], do: run(acc, true)
            reraise error, __STACKTRACE__
        end
      end)

    {reports, fleet} = run(inputs, false)

    {results, []} =
      Enum.map_reduce(metadata, reports, fn
        {id, nil}, rest -> {{id, %{"incomplete_reason" => "unknown_evidence"}}, rest}
        {id, keys}, [report | rest] -> {{id, render(report, keys)}, rest}
      end)

    {results, latency(fleet)}
  end

  defp run(inputs, prefix) do
    case Native.apply_ledger(Enum.reverse(inputs), prefix) do
      {:error, _, code} -> raise ArgumentError, Map.fetch!(@errors, code)
      result -> result
    end
  end

  defp prepare(asset) do
    capacity = asset["capacity_bit"]
    lots = asset["initial_lots"]
    start = asset["starts_at_s"]
    stop = asset["ends_at_s"]
    ensure!(is_number(start) and is_number(stop) and start <= stop, "invalid horizon")
    ensure!(nonnegative?(capacity), "invalid recorder capacity")

    Enum.each(lots, fn lot ->
      ensure!(
        nonnegative?(lot["volume_bit"]) and
          (lot["generated_at_s"] == :null or
             (is_number(lot["generated_at_s"]) and lot["generated_at_s"] <= start)),
        "invalid initial lot"
      )
    end)

    known_epochs = for lot <- lots, is_number(lot["generated_at_s"]), do: lot["generated_at_s"]

    ensure!(
      Enum.sort(known_epochs) == known_epochs,
      "initial inventory must be supplied in FIFO order"
    )

    initial = Enum.sum(Enum.map(lots, & &1["volume_bit"]))
    ensure!(initial <= capacity, "initial fill exceeds capacity")

    contacts =
      Map.new(asset["contacts"], fn c ->
        {c["contact_id"],
         Map.merge(c, %{
           "offered_bit" => 0.0,
           "delivered_bit" => 0.0,
           "store_empty_bit" => 0.0,
           "rate_limited_bit" => 0.0,
           "by_source_bit" => %{}
         })}
      end)

    ensure!(map_size(contacts) == length(asset["contacts"]), "duplicate contact")

    Enum.each(contacts, fn {id, c} ->
      ensure!(is_binary(id) and id != "", "missing contact identity")

      ensure!(
        c["capacity_kind"] in ~w(pass_capacity point_budget declared_rate),
        "invalid capacity kind"
      )

      if c["capacity_kind"] != "declared_rate",
        do: ensure!(is_binary(c["capacity_id"]), "missing capacity identity")
    end)

    write = asset["max_write_bit_s"]
    read = asset["max_read_bit_s"]
    ensure!(Enum.all?([write, read], &(is_nil(&1) or nonnegative?(&1))), "invalid bandwidth")

    rows = asset["ledger"]

    sources =
      Enum.reduce(rows, %{}, fn r, sources ->
        a = r["starts_at_s"]
        b = r["ends_at_s"]

        ensure!(
          is_number(a) and is_number(b) and start <= a and a <= b and b <= stop,
          "row outside horizon"
        )

        ensure!(is_binary(r["evidence"]) and r["evidence"] != "", "missing row evidence")
        instant = r["timing"] == "instant"

        ensure!(
          (instant and a == b) or (r["timing"] == "interval" and a < b),
          "invalid row timing"
        )

        ensure!(nonnegative?(r["amount"]), "invalid rate or instant volume")

        case r["kind"] do
          "generation" ->
            ensure!(
              is_binary(r["source_id"]) and r["source_id"] != "initial",
              "invalid generating source"
            )

          "offer" ->
            ensure!(
              Map.has_key?(contacts, r["contact_id"]) and nonnegative?(r["playback_cap"]),
              "invalid playback offer"
            )

          _ ->
            raise ArgumentError, "unknown ledger row kind"
        end

        if r["kind"] == "generation", do: Map.put(sources, r["source_id"], true), else: sources
      end)

    # Result totals fold in map enumeration order, including large maps.
    source_ids = for {id, _} <- sources, do: id
    contact_ids = for {id, _} <- contacts, do: id
    source_index = Map.new(Enum.with_index(source_ids))
    contact_index = Map.new(Enum.with_index(contact_ids))

    encoded =
      Enum.map(rows, fn r ->
        {tag, id, cap} =
          case r["kind"] do
            "generation" ->
              kind =
                case Map.get(r, "source_kind", "product") do
                  "product" -> 1
                  "continuous" -> 2
                  _ -> 3
                end

              {kind, Map.fetch!(source_index, r["source_id"]), 0}

            "offer" ->
              {0, Map.fetch!(contact_index, r["contact_id"]), number(r["playback_cap"])}
          end

        {number(r["starts_at_s"]), number(r["ends_at_s"]), number(r["amount"]), tag, id, cap}
      end)

    initial =
      for lot <- lots,
          do:
            {number(lot["volume_bit"]),
             if(lot["generated_at_s"] != :null, do: number(lot["generated_at_s"]))}

    input =
      {{number(start), number(stop), number(capacity), number(write), number(read)}, initial,
       map_size(contacts), encoded, order(length(encoded))}

    {input, {List.to_tuple(source_ids), List.to_tuple(contact_ids), contacts}}
  end

  # Small active maps traverse integer row keys in order. A larger active
  # map traverses the induced subset of the full hash trie on this runtime.
  defp order(n) when n <= 32, do: nil

  defp order(n) do
    indices = 0..(n - 1)
    ranks = indices |> Map.new(&{&1, &1}) |> Map.values() |> Enum.with_index() |> Map.new()
    {32, Enum.map(indices, &Map.fetch!(ranks, &1))}
  end

  @limit Integer.pow(2, 127)
  defp number(n) when is_integer(n) and (n < -@limit or n >= @limit),
    do: raise(ArgumentError, @errors.integer_overflow)

  defp number(n), do: n

  defp render(
         {{initial, generated, rejected, overflow, delivered, backlog}, sources, contacts,
          history, {peak, at, margin, oldest}, {censored, age}, latency},
         {source_ids, contact_ids, defaults}
       ) do
    src =
      Map.new(sources, fn {id, continuous, {finish, g, w, o, d, b}, by_contact,
                           {last, reason, completion, delay}} ->
        row = %{
          "source_kind" => if(continuous, do: "continuous", else: "product"),
          "end_s" => finish,
          "generated_bit" => g,
          "write_rejected_bit" => w,
          "overflow_bit" => o,
          "delivered_bit" => d,
          "backlog_bit" => b,
          "by_contact_bit" => Map.new(by_contact, fn {i, m} -> {elem(contact_ids, i), m} end),
          "incomplete_reason" => elem({:null, "lost", "backlog_at_horizon"}, reason),
          "completion_s" => completion || :null,
          "product_latency_s" => delay || :null
        }

        {elem(source_ids, id),
         if(is_nil(last), do: row, else: Map.put(row, "last_delivery_s", last))}
      end)

    passes =
      Enum.reduce(contacts, defaults, fn {i, offered, d, empty, limited, by_source}, acc ->
        id = elem(contact_ids, i)

        row = %{
          Map.fetch!(acc, id)
          | "offered_bit" => offered,
            "delivered_bit" => d,
            "store_empty_bit" => empty,
            "rate_limited_bit" => limited,
            "by_source_bit" =>
              Map.new(by_source, fn
                {nil, m} -> {"initial", m}
                {j, m} -> {elem(source_ids, j), m}
              end)
        }

        Map.put(acc, id, row)
      end)

    %{
      "totals" => %{
        "initial_bit" => initial,
        "generated_bit" => generated,
        "write_rejected_bit" => rejected,
        "overflow_bit" => overflow,
        "delivered_bit" => delivered,
        "backlog_bit" => backlog
      },
      "sources" => src,
      "contacts" => passes,
      "storage_history_s_bit" => Enum.map(history, &Tuple.to_list/1),
      "peak_bit" => peak,
      "peak_at_s" => at,
      "min_margin_bit" => margin,
      "oldest_known_backlog_age_s" => oldest || :null,
      "censored_delivered_bit" => censored,
      "censored_age_lower_bound_bit_s" => age,
      "latency" => latency(latency)
    }
  end

  defp latency(nil), do: %{"known_bit" => 0.0}

  defp latency({mass, low, high, mean, p50, p90, p99}),
    do: %{
      "known_bit" => mass,
      "min_s" => low,
      "max_s" => high,
      "mean_s" => mean,
      "p50_s" => p50,
      "p90_s" => p90,
      "p99_s" => p99
    }

  defp nonnegative?(x), do: is_number(x) and x >= 0
  defp ensure!(true, _), do: :ok
  defp ensure!(false, msg), do: raise(ArgumentError, msg)
end
