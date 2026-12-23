defmodule Orbital.MissionAnalysis.Scheduling.Inventory do
  @moduledoc "FIFO of committed frame products. The fluid recorder remains the physical admission test."

  def new(spec, start) do
    inventory = %{
      spec: spec,
      lots: :queue.new(),
      bits: 0,
      done: [],
      slices: [],
      history: [{start, spec.initial}]
    }

    if spec.initial > 0,
      do: append(inventory, :null, :null, :null, :null, spec.initial),
      else: inventory
  end

  def capture(inv, act, priority) do
    inv
    |> append(act["id"], act["starts_at_s"], act["ends_at_s"], priority, inv.spec.frame)
    |> record(act["ends_at_s"])
  end

  defp append(inv, id, start, stop, priority, volume) do
    deadline =
      if is_number(stop) and is_number(inv.spec.delay), do: stop + inv.spec.delay, else: :null

    lot = %{
      "activity_id" => id,
      "starts_at_s" => start,
      "capture_end_s" => stop,
      "priority" => priority,
      "volume_bit" => volume,
      "remaining_bit" => volume,
      "deadline_s" => deadline,
      "on_time_bit" => 0,
      "completion_s" => :null
    }

    %{inv | lots: :queue.in(lot, inv.lots), bits: inv.bits + volume}
  end

  def deadline(inv) do
    case :queue.peek(inv.lots) do
      {:value, lot} -> lot["deadline_s"]
      :empty -> :null
    end
  end

  def playback(inv, session) do
    inv |> consume(session, session["volume_bit"], 0) |> record(session["ends_at_s"])
  end

  defp consume(inv, row, left, offset) when left > 0 do
    {lot, rest} =
      case :queue.out(inv.lots) do
        {{:value, lot}, rest} -> {lot, rest}
        {:empty, _} -> raise ArgumentError, "joint_inventory_underflow"
      end

    bits = min(left, lot["remaining_bit"])
    rate = row["rate_bit_s"]
    start = row["starts_at_s"]
    stop = start + (offset + bits) / rate

    slice = %{
      "source_activity_id" => lot["activity_id"],
      "session_id" => row["activity_id"],
      "starts_at_s" => start + offset / rate,
      "ends_at_s" => stop,
      "volume_bit" => bits
    }

    timely =
      if is_number(lot["deadline_s"]),
        do: min(bits, max(0, (lot["deadline_s"] - start) * rate - offset)),
        else: 0

    lot = %{
      lot
      | "remaining_bit" => lot["remaining_bit"] - bits,
        "on_time_bit" => lot["on_time_bit"] + timely
    }

    inv = %{inv | bits: inv.bits - bits, slices: [slice | inv.slices]}

    inv =
      if lot["remaining_bit"] == 0 do
        %{inv | lots: rest, done: [%{lot | "completion_s" => stop} | inv.done]}
      else
        %{inv | lots: :queue.in_r(lot, rest)}
      end

    if left == bits, do: inv, else: consume(inv, row, left - bits, offset + bits)
  end

  defp record(inv, t), do: %{inv | history: [{t, inv.bits} | inv.history]}

  def report(inv, horizon) do
    products = Enum.reverse(inv.done, :queue.to_list(inv.lots)) |> Enum.map(&finish(&1, horizon))
    captures = Enum.reject(products, &(&1["activity_id"] == :null))

    %{
      "products" => products,
      "slices" => Enum.reverse(inv.slices),
      "backlog_s_bit" => for({t, b} <- Enum.reverse(inv.history), do: [t, b]),
      "by_priority" =>
        Map.new(Enum.group_by(captures, &to_string(&1["priority"])), fn {k, rs} ->
          {k, summary(rs)}
        end),
      "totals" => summary(products)
    }
  end

  defp finish(lot, horizon) do
    t = lot["completion_s"]
    due = lot["deadline_s"]
    pending = lot["remaining_bit"]
    dated = is_number(due)

    reason =
      cond do
        lot["activity_id"] == :null -> "undated_preload"
        pending > 0 -> "backlog_at_horizon"
        true -> :null
      end

    Map.merge(lot, %{
      "reason" => reason,
      "latency_s" => if(reason == :null, do: t - lot["capture_end_s"], else: :null),
      "lateness_s" => if(dated and is_number(t), do: max(0, t - due), else: :null),
      "delivered_bit" => lot["volume_bit"] - pending,
      "late_bit" =>
        if(dated and due <= horizon, do: lot["volume_bit"] - lot["on_time_bit"], else: 0),
      "censored_pending_bit" => if(dated and due > horizon, do: pending, else: 0)
    })
  end

  defp summary(rows) do
    totals =
      Map.new(~w(volume_bit delivered_bit remaining_bit late_bit censored_pending_bit), fn k ->
        {k, Enum.sum_by(rows, & &1[k])}
      end)

    times = for r <- rows, is_number(r["latency_s"]), do: r["latency_s"]
    Map.put(totals, "max_latency_s", Enum.max(times, fn -> :null end))
  end
end
