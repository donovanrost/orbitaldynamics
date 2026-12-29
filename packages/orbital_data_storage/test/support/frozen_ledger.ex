defmodule Orbital.DataStorage.FrozenLedger do
  @moduledoc false
  alias Orbital.DataStorage.{FrozenLatency, Recorder}

  def reduce(asset) do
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

    q =
      for l <- lots,
          l["volume_bit"] > 0 do
        epoch = if is_number(l["generated_at_s"]), do: l["generated_at_s"] - start, else: :null
        {l["volume_bit"], epoch, epoch, [{"initial", 1.0}]}
      end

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

    state = %{
      q: :queue.from_list(q),
      queued: initial,
      stored: initial,
      peak: initial,
      peak_at: start,
      pieces: [],
      censored: 0.0,
      censored_age_lower_bound_bit_s: 0.0,
      sources: %{},
      contacts: contacts,
      history: [[start, initial]],
      start: start,
      last: start
    }

    state = Map.merge(state, %{write: asset["max_write_bit_s"], read: asset["max_read_bit_s"]})

    ensure!(
      Enum.all?([state.write, state.read], &(is_nil(&1) or nonnegative?(&1))),
      "invalid bandwidth"
    )

    events = events(asset["ledger"], start, stop, contacts)

    {state, _} =
      Enum.reduce(events, {state, %{}}, fn {epoch, changes}, {state, active} ->
        state = apply_flow(state, Map.values(active), state.last, epoch, capacity, false)
        instant = for {:instant, _, row} <- changes, do: row
        state = apply_flow(state, instant, epoch, epoch, capacity, true)

        active =
          Enum.reduce(changes, active, fn
            {:start, i, row}, active -> Map.put(active, i, row)
            {:stop, i, _}, active -> Map.delete(active, i)
            _, active -> active
          end)

        {%{state | last: epoch}, active}
      end)

    state = record_fill(state, stop, state.stored)
    finish(state, initial, capacity, stop)
  end

  defp events(rows, start, stop, contacts) do
    rows
    |> Enum.with_index()
    |> Enum.flat_map(fn {r, i} ->
      a = r["starts_at_s"]
      b = r["ends_at_s"]

      ensure!(
        is_number(a) and is_number(b) and start <= a and a <= b and b <= stop,
        "row outside horizon"
      )

      ensure!(is_binary(r["evidence"]) and r["evidence"] != "", "missing row evidence")
      instant = r["timing"] == "instant"
      ensure!((instant and a == b) or (r["timing"] == "interval" and a < b), "invalid row timing")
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

      if instant do
        [{a * 1.0, {:instant, i, r}}]
      else
        [{a * 1.0, {:start, i, r}}, {b * 1.0, {:stop, i, r}}]
      end
    end)
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.chunk_by(&elem(&1, 0))
    |> Enum.map(fn [{t, _} | _] = group -> {t, Enum.map(group, &elem(&1, 1))} end)
  end

  defp record_fill(%{history: [[prev, last] | _]} = state, t, fill)
       when prev == t and last == fill, do: state

  defp record_fill(state, t, fill), do: %{state | history: [[t, fill] | state.history]}

  defp apply_flow(state, [], _, b, _, _), do: record_fill(state, b, state.stored)

  defp apply_flow(state, rows, a, b, cap, instant) do
    {gens, offers} = Enum.split_with(rows, &(&1["kind"] == "generation"))
    ensure!(length(offers) <= 1, "overlapping playback allocations")
    generation = Enum.sum(Enum.map(gens, & &1["amount"]))
    contact = List.first(offers)
    offer = if contact, do: contact["amount"], else: 0
    tx = if contact, do: contact["playback_cap"], else: 0
    dt = if instant, do: 1, else: b - a
    write = if instant or is_nil(state.write), do: generation, else: min(generation, state.write)

    drain =
      if instant or is_nil(state.read), do: min(offer, tx), else: min(min(offer, tx), state.read)

    {next, _, _, overflow, rejected, empty, _, _} =
      Recorder.balance(state.stored, cap, generation, write, offer, drain, drain, dt)

    weights =
      for row <- gens, row["amount"] > 0, do: {row["source_id"], row["amount"] / generation}

    sources =
      Enum.reduce(gens, state.sources, fn row, sources ->
        id = row["source_id"]
        kind = Map.get(row, "source_kind", "product")
        ensure!(kind in ~w(product continuous), "invalid source kind")
        share = if generation > 0, do: row["amount"] / generation, else: 0

        src =
          Map.get(sources, id, %{
            "source_kind" => kind,
            "generated_bit" => 0,
            "write_rejected_bit" => 0,
            "overflow_bit" => 0,
            "end_s" => row["ends_at_s"],
            "delivered_bit" => 0,
            "by_contact_bit" => %{}
          })

        ensure!(src["source_kind"] == kind, "conflicting source classifications")

        src = %{
          src
          | "generated_bit" => src["generated_bit"] + row["amount"] * dt,
            "write_rejected_bit" => src["write_rejected_bit"] + rejected * share,
            "overflow_bit" => src["overflow_bit"] + overflow * share,
            "end_s" => max(src["end_s"], row["ends_at_s"])
        }

        Map.put(sources, id, src)
      end)

    state = %{state | sources: sources}

    state =
      if contact do
        id = contact["contact_id"]

        update_in(state.contacts[id], fn c ->
          %{
            c
            | "offered_bit" => c["offered_bit"] + offer * dt,
              "store_empty_bit" => c["store_empty_bit"] + empty,
              "rate_limited_bit" => c["rate_limited_bit"] + (offer - drain) * dt
          }
        end)
      else
        state
      end

    pieces = Recorder.pieces(state.stored, cap, write, drain, dt)

    {state, _} =
      Enum.reduce(pieces, {state, a - state.start}, fn {duration, w, d}, {state, t} ->
        end_s = if instant, do: t, else: min(b - state.start, t + duration)
        q = if w > 0, do: :queue.in({w * duration, t, end_s, weights}, state.q), else: state.q
        state = %{state | q: q, queued: state.queued + w * duration}

        state =
          if d > 0, do: consume(state, d * duration, t, end_s, contact["contact_id"]), else: state

        fill = min(cap, max(0, state.stored + (w - d) * duration))

        state =
          if fill > state.peak,
            do: %{state | peak: fill, peak_at: state.start + end_s},
            else: state

        {record_fill(%{state | stored: fill}, state.start + end_s, fill), end_s}
      end)

    state = if next == 0 or next == cap, do: reconcile(state, next, cap), else: state
    %{state | stored: next}
  end

  defp reconcile(state, fill, capacity) when fill == 0, do: reconcile_empty(state, capacity)

  defp reconcile(state, _, capacity) do
    delta = capacity - state.queued
    ensure!(abs(delta) <= 1.0e-9 * max(1, capacity), "FIFO capacity differs from recorder")
    %{state | q: adjust_tail(state.q, delta), queued: capacity}
  end

  defp reconcile_empty(state, capacity) do
    residual = Enum.sum(for {v, _, _, _} <- :queue.to_list(state.q), do: v)
    ensure!(residual <= 1.0e-9 * max(1, capacity), "FIFO inventory remains in empty recorder")
    %{state | q: :queue.new(), queued: 0.0}
  end

  defp adjust_tail(q, delta) when delta == 0, do: q

  defp adjust_tail(q, delta) do
    {{:value, {v, a, b, weights}}, rest} = :queue.out_r(q)

    if v + delta > 0,
      do: :queue.in({v + delta, a, b, weights}, rest),
      else: adjust_tail(rest, v + delta)
  end

  defp consume(state, demand, a, b, contact) do
    case :queue.out(state.q) do
      {:empty, _} ->
        ensure!(demand <= 1.0e-9 * max(1, state.peak), "delivery exceeds admitted inventory")
        state

      {{:value, {volume, first, last, weights}}, q} ->
        taken = min(volume, demand)
        delivered_at = if demand == taken, do: b, else: a + (b - a) * (taken / demand)

        generated_at =
          cond do
            first == :null -> :null
            volume == taken -> last
            true -> first + (last - first) * (taken / volume)
          end

        q =
          if taken == volume,
            do: q,
            else: :queue.in_r({volume - taken, generated_at, last, weights}, q)

        state = %{state | q: q, queued: state.queued - taken}

        state =
          if first == :null do
            %{
              state
              | censored: state.censored + taken,
                censored_age_lower_bound_bit_s:
                  state.censored_age_lower_bound_bit_s +
                    taken * (a + (delivered_at - a) / 2)
            }
          else
            %{
              state
              | pieces: [
                  {max(0, a - first), max(0, delivered_at - generated_at), taken} | state.pieces
                ]
            }
          end

        state =
          Enum.reduce(weights, state, fn {id, share}, state ->
            mass = taken * share
            c = state.contacts[contact]

            c = %{
              c
              | "delivered_bit" => c["delivered_bit"] + mass,
                "by_source_bit" => Map.update(c["by_source_bit"], id, mass, &(&1 + mass))
            }

            state = put_in(state.contacts[contact], c)

            if id == "initial" do
              state
            else
              update_in(state.sources[id], fn src ->
                src
                |> Map.put("last_delivery_s", state.start + delivered_at)
                |> Map.update!("delivered_bit", &(&1 + mass))
                |> Map.update!(
                  "by_contact_bit",
                  &Map.update(&1, contact, mass, fn n -> n + mass end)
                )
              end)
            end
          end)

        if demand > taken,
          do: consume(state, demand - taken, delivered_at, b, contact),
          else: state
    end
  end

  defp finish(state, initial, capacity, stop) do
    remaining = :queue.to_list(state.q)

    backlog =
      Enum.reduce(remaining, %{}, fn {v, _, _, weights}, m ->
        Enum.reduce(weights, m, fn {id, w}, m -> Map.update(m, id, v * w, &(&1 + v * w)) end)
      end)

    sources =
      Map.new(state.sources, fn {id, src} ->
        left = Map.get(backlog, id, 0)

        reason =
          cond do
            src["source_kind"] == "continuous" -> :null
            src["write_rejected_bit"] + src["overflow_bit"] > 0 -> "lost"
            left > 0 -> "backlog_at_horizon"
            true -> :null
          end

        completion =
          if reason == :null and src["source_kind"] == "product",
            do: Map.get(src, "last_delivery_s", :null),
            else: :null

        latency = if is_number(completion), do: max(0, completion - src["end_s"]), else: :null

        {id,
         Map.merge(src, %{
           "backlog_bit" => left,
           "incomplete_reason" => reason,
           "completion_s" => completion,
           "product_latency_s" => latency
         })}
      end)

    totals =
      Map.new(~w(generated_bit write_rejected_bit overflow_bit), fn k ->
        {k, Enum.sum(for {_, s} <- sources, do: s[k])}
      end)
      |> Map.merge(%{
        "initial_bit" => initial,
        "backlog_bit" => state.stored,
        "delivered_bit" => Enum.sum(for {_, c} <- state.contacts, do: c["delivered_bit"])
      })

    ages = for {_, first, _, _} <- remaining, is_number(first), do: stop - state.start - first

    {%{
       "totals" => totals,
       "sources" => sources,
       "contacts" => state.contacts,
       "storage_history_s_bit" => Enum.reverse(state.history),
       "peak_bit" => state.peak,
       "peak_at_s" => state.peak_at,
       "min_margin_bit" => capacity - state.peak,
       "oldest_known_backlog_age_s" => Enum.max(ages, fn -> :null end),
       "latency" => FrozenLatency.summary(state.pieces),
       "censored_delivered_bit" => state.censored,
       "censored_age_lower_bound_bit_s" => state.censored_age_lower_bound_bit_s
     }, state.pieces}
  end

  defp nonnegative?(x), do: is_number(x) and x >= 0
  defp ensure!(true, _), do: :ok
  defp ensure!(false, msg), do: raise(ArgumentError, msg)
end
