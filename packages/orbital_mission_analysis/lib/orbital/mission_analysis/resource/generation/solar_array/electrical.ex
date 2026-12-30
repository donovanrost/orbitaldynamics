defmodule Orbital.MissionAnalysis.Resource.Generation.SolarArray.Electrical do
  @moduledoc """
  Per-channel direct transfer and ideal global tracking. One cell
  technology per installation. Strings may span different thermal nodes and
  illuminated panels on the same channel.
  """
  alias Orbital.Foundation.Arguments, as: A
  alias __MODULE__.Curve

  @units %{
    "il_a" => "A",
    "voc_v" => "V",
    "a_v" => "V",
    "series_ohm" => "Ohm",
    "shunt_ohm" => "Ohm",
    "alpha_il_a_k" => "A/K",
    "beta_voc_v_k" => "V/K",
    "reference_k" => "K",
    "reference_w_m2" => "W/m2",
    "min_k" => "K",
    "max_k" => "K",
    "max_w_m2" => "W/m2",
    "iam_b" => "1"
  }
  def units, do: @units

  defp fields(m, required, optional \\ []) do
    unless is_map(m), do: raise(ArgumentError, "expected electrical object")
    A.fields!(m, required ++ Map.keys(Map.take(m, optional)), "electrical array")
  end

  defp num(m, k, l, h), do: A.number!(m[k], k, l, h)
  defp factor(m, k), do: num(m, k, 0, 1)

  defp count(m, k, limit) do
    unless is_integer(m[k]) and m[k] in 1..limit, do: raise(ArgumentError, "invalid #{k}")
    m[k]
  end

  defp list(xs, n) when is_list(xs) and length(xs) in 1..n//1, do: xs
  defp list(_, n), do: raise(ArgumentError, "expected 1..#{n} electrical entries")

  def prepare(e, panels, shaded \\ false) do
    fields(e, ~w(cell channels), ~w(radiation transmission))
    cell = e["cell"]
    fields(cell, Map.keys(@units) -- ["iam_b"], ["iam_b"])
    ref = num(cell, "reference_k", 100, 600)

    base = %{
      t: ref,
      reference: num(cell, "reference_w_m2", 100, 5000),
      min: num(cell, "min_k", 100, ref),
      max: num(cell, "max_k", ref, 600),
      limit: num(cell, "max_w_m2", cell["reference_w_m2"], 10000),
      il: num(cell, "il_a", 0.001, 100),
      voc: num(cell, "voc_v", 0.01, 10),
      a: num(cell, "a_v", 0.001, 2),
      rs: num(cell, "series_ohm", 0, 100),
      shunt: num(cell, "shunt_ohm", 1, 1.0e8),
      alpha: num(cell, "alpha_il_a_k", -1, 1),
      beta: num(cell, "beta_voc_v_k", -0.1, 0.1),
      b: A.number!(Map.get(cell, "iam_b", 0), "iam_b", 0, 1),
      optical: 1.0
    }

    radiation =
      Map.get(e, "radiation", %{
        "fluence_1mev_e_cm2" => 0,
        "il_remaining" => 1,
        "voc_remaining" => 1
      })

    fields(radiation, ~w(fluence_1mev_e_cm2 il_remaining voc_remaining))
    fluence = num(radiation, "fluence_1mev_e_cm2", 0, 1.0e20)
    il = factor(radiation, "il_remaining")
    voc = factor(radiation, "voc_remaining")
    if fluence == 0 and (il != 1 or voc != 1), do: raise(ArgumentError, "loss at zero fluence")

    c = %{
      base
      | il: base.il * il,
        voc: base.voc * voc,
        optical: A.number!(Map.get(e, "transmission", 1), "transmission", 0, 1)
    }

    for m <- [base, c], t <- [m.min, m.max] do
      translated(m, t)
    end

    channels = Enum.map(list(e["channels"], 8), &channel/1)
    bus = Enum.any?(channels, &Map.has_key?(&1, :direct))

    if bus and not Enum.all?(channels, &Map.has_key?(&1, :direct)),
      do: raise(ArgumentError, "battery bus requires all channels to be direct")

    ids = Enum.map(channels, & &1.id)

    strings =
      for {p, index} <- Enum.with_index(panels),
          {s, i} <- Enum.with_index(list(p["strings"], 16)),
          do: layout(s, index, c, if(shaded, do: i))

    unless length(strings) <= 16 and
             Enum.sort(ids) == Enum.sort(Enum.uniq(Enum.map(strings, & &1.channel))),
           do:
             raise(ArgumentError, "expected up to 16 string types and unique populated channels")

    nodes = for s <- strings, s.node, do: s.node

    channels =
      Enum.map(channels, fn ch ->
        Map.put(ch, :strings, Enum.filter(strings, &(&1.channel == ch.id)))
      end)

    {%{
       channels: channels,
       nodes: Enum.uniq(nodes),
       cell: c,
       bound_peak: if(bus, do: :unknown, else: bound_peak(channels, c))
     }, remaining(base, c)}
  end

  defp translated(c, t) do
    dt = t - c.t
    a = c.a * t / c.t
    il = c.il + c.alpha * dt
    voc = c.voc + c.beta * dt

    unless il - voc / c.shunt > 1.0e-8 and voc / a >= 1 and voc / a <= 150,
      do: raise(ArgumentError, "invalid diode parameters over temperature envelope")

    %{
      il: il,
      i0: (il - voc / c.shunt) / (:math.exp(voc / a) - 1.0),
      a: a,
      shunt: c.shunt,
      reference: c.reference
    }
  end

  defp reference(c) do
    s =
      Map.merge(translated(c, c.t), %{
        r: c.rs,
        rs: 0.0,
        block: 0.0,
        bypass: 0.0,
        count: 1,
        groups: [{1, 1.0}]
      })

    strings = [Curve.string(s, c.reference * c.optical)]
    {v, i} = Curve.mpp(strings, 0.0, 100.0)
    {Curve.current(strings, 0.0), v, v * i}
  end

  defp remaining(base, c) do
    {i, v, p} = reference(base)
    {j, w, q} = reference(c)
    %{"isc_remaining" => j / i, "vmp_remaining" => w / v, "pmp_remaining" => q / p}
  end

  defp layout(s, index, c, i) do
    fields(
      s,
      ~w(channel count cells_per_group mask harness_ohm blocking_v bypass_v) ++
        if(i, do: ~w(groups_m cell_grid copy_pitch_m), else: []),
      ~w(temperature_k temperature_node)
    )

    n = count(s, "cells_per_group", 256)
    mask = Enum.map(list(s["mask"], 8), &A.number!(&1, "mask", 0, 1))

    groups =
      if Enum.uniq(mask) == [hd(mask)],
        do: [{n * length(mask), hd(mask)}],
        else: Enum.map(mask, &{n, &1})

    harness = num(s, "harness_ohm", 0, 100)

    {r, rs} =
      if length(groups) == 1, do: {harness + n * length(mask) * c.rs, 0.0}, else: {harness, c.rs}

    layout = %{
      channel: A.id!(s["channel"]),
      panel: index,
      groups: groups,
      harness: harness,
      r: r,
      rs: rs,
      count: count(s, "count", 10000),
      block: num(s, "blocking_v", 0, 10),
      bypass: num(s, "bypass_v", 0, 10)
    }

    layout =
      if i,
        do: Map.merge(layout, %{index: i, cells: n}),
        else: layout

    case Map.take(s, ~w(temperature_node temperature_k)) do
      %{"temperature_node" => id} = m when map_size(m) == 1 ->
        Map.put(layout, :node, A.id!(id))

      %{"temperature_k" => t} = m when map_size(m) == 1 ->
        t = A.number!(t, "temperature_k", 100, 600)
        Map.merge(layout, %{node: nil, temperature: t}) |> condition(c, t)

      _ ->
        raise ArgumentError, "choose one string temperature source"
    end
  end

  defp condition(s, c, t) when is_number(t) and t >= c.min and t <= c.max,
    do: Map.merge(s, translated(c, t))

  defp condition(s, _, _), do: Map.put(s, :outside, true)

  defp channel(%{"kind" => "battery_bus"} = m) do
    fields(m, ~w(id kind))
    %{id: A.id!(m["id"]), direct: true}
  end

  defp channel(m) do
    kind = m["kind"]

    extra =
      case kind do
        "det_bus" -> ~w(bus_v)
        "mppt" -> ~w(min_v max_v tracking_efficiency)
        _ -> raise ArgumentError, "invalid electrical channel"
      end

    fields(
      m,
      ~w(id kind conversion_efficiency) ++ extra,
      ~w(max_input_w max_output_w) ++ if(kind == "det_bus", do: ["max_current_a"], else: [])
    )

    {lo, hi, tracking} =
      if kind == "det_bus" do
        v = num(m, "bus_v", 1.0e-6, 1.0e6)
        {v, v, 1.0}
      else
        lo = num(m, "min_v", 0, 1.0e6)
        hi = num(m, "max_v", lo, 1.0e6)
        if hi == lo, do: raise(ArgumentError, "empty tracking window")
        {lo, hi, factor(m, "tracking_efficiency")}
      end

    limit = fn k -> A.number!(Map.get(m, k, 1.0e15), k, 0, 1.0e15) end

    %{
      id: A.id!(m["id"]),
      lo: lo,
      hi: hi,
      tracking: tracking,
      eff: factor(m, "conversion_efficiency"),
      input: limit.("max_input_w"),
      output: limit.("max_output_w"),
      amps: limit.("max_current_a")
    }
  end

  # At fixed junction voltage u the flux derivative of current has the
  # sign of IL(T) - u/Rsh. Bound u at maximum flux, including all reverse
  # voltages. Thus at fixed current each group voltage increases with flux.
  # Subtracting series drops and clamping at the bypass drop preserve order,
  # as do inversion at fixed V, blocking, parallel addition, maximizing V*I
  # over a fixed window, tracking, conversion and each channel limit.
  defp bound_peak(channels, c) do
    peak =
      for ch <- channels, s <- ch.strings, reduce: 0.0 do
        acc ->
          if s.node != nil or is_map_key(s, :outside), do: throw(:unknown)
          il = s.il * (c.limit / s.reference)
          hi = s.a * :math.log(1.0 + il / s.i0)
          if hi * (1 + 1.0e-10) >= s.il * s.shunt, do: throw(:unknown)
          # A producing branch needs at least one positive group, hence I <= IL.
          acc + s.count * il * hi * Enum.sum_by(s.groups, &elem(&1, 0))
      end

    peak = peak * (1 + 1.0e-9)
    if peak < 1.0e12, do: peak, else: :unknown
  catch
    :unknown -> :unknown
  end

  def floor_power(e, panels, flux) do
    incidence = Enum.map(panels, &%{"incidence_cosine" => &1["minimum_cosine"]})
    {_, row} = evaluate(e, incidence, flux, %{})

    channels =
      Enum.zip_with(row["channels"], e.channels, fn result, ch ->
        # Root stops at ~2e-14 relative in voltage. Allow additional loss
        # through the exponential and W conversion, including near dropout
        # where relative error alone cannot cover cancellation.
        count = Enum.sum_by(ch.strings, & &1.count)
        floor = max(0.0, result["bus_w"] * (1 - 1.0e-9) - count * 1.0e-9)
        %{"id" => ch.id, "minimum_bus_w" => floor}
      end)

    %{
      "channels" => channels,
      "minimum_lit_generation_w" => Enum.sum_by(channels, & &1["minimum_bus_w"])
    }
  end

  def evaluate(e, panels, flux, temperatures, full \\ false) do
    c = e.cell

    channels =
      for ch <- e.channels do
        strings =
          for s <- ch.strings do
            if s.node && is_nil(temperatures[s.node]), do: throw(:solar_temperature_missing)
            s = if s.node, do: condition(s, c, temperatures[s.node]), else: s
            cosine = Enum.at(panels, s.panel)["incidence_cosine"]
            g = flux * max(0.0, (1.0 + c.b) * cosine - c.b) * c.optical

            if is_map_key(s, :outside) or
                 Enum.any?(s.groups, fn {_, mask} -> g * mask > c.limit end),
               do: throw(:solar_operating_envelope)

            Curve.string(s, g)
          end

        {ch, strings}
      end

    case channels do
      [{%{direct: true}, _} | _] ->
        {{:battery_bus, channels}, %{"model" => "electrical_solar_array_v1"}}

      _ ->
        regulated(channels, full)
    end
  end

  defp regulated(channels, full) do
    rows =
      for {ch, strings} <- channels do
        {v, i} =
          if ch.lo == ch.hi,
            do: {ch.lo, Curve.current(strings, ch.lo)},
            else: Curve.mpp(strings, ch.lo, ch.hi)

        row = channel_row(ch, v, i)
        available = row["available_w"]

        if full do
          shared = peak(strings)

          isolated =
            case strings do
              [_] -> shared
              _ -> Enum.sum_by(strings, &peak([&1]))
            end

          Map.merge(row, %{
            "unrestricted_mpp_w" => shared,
            "parallel_mismatch_w" => max(0.0, isolated - shared),
            "operating_point_loss_w" => max(0.0, shared - available)
          })
        else
          row
        end
      end

    watts = Enum.reduce(rows, 0.0, &(&1["bus_w"] + &2))
    {watts, %{"model" => "electrical_solar_array_v1", "bus_w" => watts, "channels" => rows}}
  end

  @doc false
  def channel_row(ch, v, i) do
    available = v * i
    tracked = available * ch.tracking
    accepted = min(tracked, min(ch.input, v * ch.amps))
    converted = accepted * ch.eff
    bus = min(converted, ch.output)

    %{
      "id" => ch.id,
      "voltage_v" => v,
      "current_a" => i,
      "available_w" => available,
      "tracking_loss_w" => available - tracked,
      "input_clipped_w" => tracked - accepted,
      "conversion_loss_w" => accepted - converted,
      "output_clipped_w" => converted - bus,
      "bus_w" => bus
    }
  end

  defp peak(strings) do
    {v, i} = Curve.mpp(strings, 0.0, 1.0e6)
    v * i
  end
end
