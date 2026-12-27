defmodule Orbital.Link.Optical do
  @moduledoc """
  Directed free-space optical budgets over packed crosslink or ground geometry.
  See the package README for detector conventions, units and sampling limits.
  """
  alias Orbital.Foundation.Arguments
  alias Orbital.Link.Capacity
  alias Orbital.Link.Optical.{Channel, Cloud, Native, Sensitivity}
  @pi :math.pi()
  @outputs ~w(received_w background_w required_w margin_db mode_index information_rate_bps static_loss_db mean_loss_db residual_rad fade_probability on_axis_w allocated_loss_db saturated_mask)a
  @ground ~w(molecular_depth aerosol_depth fried_m isoplanatic_rad rytov_variance log_variance scintillation_index weak_limit core_fraction halo_rad residual_tilt_rad correction_gain correlation regime short_rad long_rad long_m extinction phase anisoplanatic spreading scintillation_allocation near_field large_scale_log_strength small_scale_log_strength aperture_log_variance pointing_scintillation_index received_scintillation_index)a
  @angles %{
    ab: %{sun: :b_sun_rad, moon: :b_moon_rad, earth: :b_sunlit_earth_rad},
    ba: %{sun: :a_sun_rad, moon: :a_moon_rad, earth: :a_sunlit_earth_rad}
  }

  @doc "Validate terminal maps and prepare a reusable one-way budget. Wavelength is in metres."
  def prepare(tx, rx, link, modes, policy) do
    wavelength = number(link.wavelength_m, :wavelength_m, 1.0e-8, 1.0e-3)
    photon = 6.62607015e-34 * 299_792_458 / wavelength
    power = number(tx.power_w, :power_w, 1.0e-12, 1.0e10)
    tx_eta = efficiency(tx.efficiencies)
    common = efficiency(rx.efficiencies)
    coupling = efficiency(rx.signal_efficiencies)
    diameter = number(rx.diameter_m, :diameter_m, wavelength * 100, 1000)
    gamma = number(rx.obscuration, :obscuration, 0, 0.999)
    area = @pi / 4 * diameter * diameter * (1 - gamma * gamma)
    gain = 4 * @pi * area / (wavelength * wavelength)
    fov = number(rx.fov_rad, :fov_rad, 1.0e-12, 0.1)
    width = number(rx.filter_nm, :filter_nm, 1.0e-9, 1.0e5)
    solid = 4 * @pi * :math.pow(:math.sin(fov / 2), 2)
    constant = number(Map.get(rx, :background_w, 0), :background_w, 0, 1.0e10)

    bodies =
      for {body, value} <- Enum.sort(rx.bodies) do
        {r, l} =
          case {body, value} do
            {:earth, l} ->
              {0.0, l}

            {b, {radius, l}} when b in [:sun, :moon] ->
              {number(radius, :radius_rad, 1.0e-9, 0.1), l}

            _ ->
              raise ArgumentError, "invalid background body"
          end

        {body, {r, number(l, :radiance, 0, 1.0e15) * area * solid * width * common}}
      end

    channel =
      if opts = link[:channel], do: Channel.prepare(opts, wavelength, diameter, gamma, tx.beam)

    background = channel && channel.background

    maximum =
      Enum.reduce(bodies, constant + (background || 0), fn {_, {_, p}}, acc -> acc + p end)

    unless is_list(modes) and length(modes) in 1..16,
      do: raise(ArgumentError, "supply 1 to 16 modes")

    prepared = Enum.map(modes, &Sensitivity.prepare(&1, photon, maximum))

    unless Enum.chunk_every(prepared, 2, 1, :discard)
           |> Enum.all?(fn [a, b] -> a.rate < b.rate end),
           do: raise(ArgumentError, "modes must increase in net rate")

    allocation =
      case policy.jitter do
        :mean -> 0.0
        {:fade, p} -> number(p, :probability, 1.0e-9, 0.5)
      end

    sigma = number(link.sigma_rad, :sigma_rad, 0, 0.01)
    if sigma > 0 and sigma < 1.0e-15, do: raise(ArgumentError, "jitter below numeric range")

    config = %{
      channel: channel,
      beam: beam(tx.beam, wavelength),
      sigma: sigma,
      bias: number(link.bias_rad, :bias_rad, 0, 0.1),
      compensation: compensation(link.compensation),
      policy: allocation,
      reserve: number(policy.margin_db, :margin_db, 0, 100),
      constant: constant,
      bodies: Enum.map(bodies, &elem(&1, 1)),
      fov: fov,
      modes: prepared,
      link: power * tx_eta * gain * common * coupling * :math.pow(wavelength / (4000 * @pi), 2)
    }

    {native, peak, divergence} = Native.prepare(config)

    terms = %{
      power_w: power,
      tx_efficiency: tx_eta,
      tx_gain: peak,
      rx_gain: gain,
      rx_efficiency: common,
      signal_efficiency: coupling,
      channel: 1.0
    }

    %{
      native: native,
      atmospheric: channel != nil,
      inputs:
        cond do
          background -> [:elevation_rad, :background_w]
          channel -> [:elevation_rad]
          true -> []
        end,
      max_rate_bps: List.last(prepared).rate,
      bodies: Enum.map(bodies, &elem(&1, 0)),
      terms: terms,
      divergence_rad: divergence,
      wavelength_m: wavelength,
      photon_j: photon,
      modes: modes,
      efficiencies: %{tx: tx.efficiencies, rx: rx.efficiencies, signal: rx.signal_efficiencies}
    }
  end

  defp beam({:gaussian, angle}, _),
    do: {number(angle, :divergence_rad, 1.0e-10, 0.1), 0.0, 0.0, 0.0}

  defp beam({:aperture, d, g, a}, w),
    do:
      {0.0, number(d, :diameter_m, 100 * w, 1000) / w, number(a, :truncation, 0.05, 2.5),
       number(g, :obscuration, 0, 0.9)}

  defp compensation(:none), do: {0.0, 0.0}
  defp compensation({:fixed, x}), do: {-1.0, number(x, :offset_rad, 0, 0.1)}

  defp compensation({:tracking, r, e}),
    do: {number(r, :range_rad, 0, 0.1), 1 - number(e, :scale_error, -1, 1)}

  defp efficiency(map) when is_map(map) do
    value = Enum.reduce(Enum.sort(map), 1.0, fn {k, v}, acc -> acc * number(v, k, 1.0e-15, 1) end)
    if value < 1.0e-15, do: raise(ArgumentError, "efficiency product too small")
    value
  end

  defp number(x, key, a, b), do: Arguments.number!(x, key, a, b)

  @doc "Input manifest for a directed scan. The second endpoint receives for :ab."
  def columns(model, direction) do
    angles = Map.fetch!(@angles, direction)

    [:time_s, :range_km, :paa_rad | Enum.map(model.bodies, &Map.fetch!(angles, &1))] ++
      model.inputs
  end

  @doc "Evaluate one geometry row. Supply a receiver-specific row for :ab or :ba."
  def budget(model, sample, direction \\ :ab) do
    buffers =
      for key <- columns(model, direction) do
        value = Map.fetch!(sample, key)

        x =
          if is_nil(value) and key in [:a_sunlit_earth_rad, :b_sunlit_earth_rad],
            do: -1.0e300,
            else: value

        <<x::float-native>>
      end

    outputs = outputs(model)

    {data, [], levels} =
      Native.evaluate(model.native, buffers, [], Enum.to_list(0..(length(outputs) - 1)), nil)

    row = Map.new(Enum.zip(outputs, data), fn {k, <<x::float-native>>} -> {k, x} end)

    terms =
      Map.put(
        model.terms,
        :path,
        :math.pow(model.wavelength_m / (4000 * @pi * sample.range_km), 2)
      )

    {row, terms} =
      cond do
        not model.atmospheric ->
          {row, Map.put(terms, :pointing, row.received_w / row.on_axis_w)}

        row.fried_m == -1.0e300 ->
          row = Map.merge(row, Map.new(@ground, &{&1, nil}))
          {Map.put(row, :domain_limit, true), Map.put(terms, :channel, 0.0)}

        true ->
          row =
            if row.fried_m < 0,
              do: %{row | fried_m: :infinity, isoplanatic_rad: :infinity},
              else: row

          row =
            Map.merge(row, %{
              pointing_scintillation_index: available(row.pointing_scintillation_index),
              received_scintillation_index: available(row.received_scintillation_index),
              domain_limit: false,
              weak_limit: row.weak_limit == 1,
              near_field: row.near_field == 1,
              regime: elem({:vacuum, :core, :mixed, :halo}, trunc(row.regime))
            })

          terms =
            terms
            |> Map.delete(:channel)
            |> Map.merge(
              Map.take(row, [
                :extinction,
                :phase,
                :anisoplanatic,
                :spreading,
                :scintillation_allocation
              ])
            )

          pointing =
            if row.on_axis_w * row.scintillation_allocation == 0,
              do: :math.pow(10, -row.allocated_loss_db / 10),
              else: row.received_w / (row.on_axis_w * row.scintillation_allocation)

          {row, Map.put(terms, :pointing, pointing)}
      end

    modes =
      Enum.zip_with(model.modes, levels, fn m, {p, margin, outage} ->
        %{
          saturated: p < 0,
          required_w: if(p < 0, do: :infinity, else: p),
          required_dbw: if(p < 0, do: :infinity, else: db(p)),
          information_rate_bps: m.channel_bps * m.net_fraction,
          coding_db: m.coding_db,
          implementation_db: m.implementation_db,
          photons_per_bit: if(p < 0, do: :infinity, else: p / (model.photon_j * m.channel_bps)),
          margin_db: margin,
          fade_probability: outage
        }
      end)

    Map.merge(row, %{
      required_w: if(row.required_w < 0, do: :infinity, else: row.required_w),
      terms: terms,
      terms_db: Map.new(terms, fn {k, v} -> {k, db(v)} end),
      received_dbw: db(row.received_w),
      background_dbw: db(row.background_w),
      efficiencies_db:
        Map.new(model.efficiencies, fn {side, factors} ->
          {side, Map.new(factors, fn {name, value} -> {name, db(value)} end)}
        end),
      efficiencies: model.efficiencies,
      divergence_rad: model.divergence_rad,
      modes: modes
    })
  end

  defp available(-1.0e300), do: nil
  defp available(x), do: x

  defp outputs(%{atmospheric: true}), do: @outputs ++ @ground
  defp outputs(_), do: @outputs
  defp db(value) when value == 0, do: :negative_infinity
  defp db(value), do: 10 * :math.log10(value)

  @doc "Integrate usable windows and optionally return native f64 diagnostic columns."
  def evaluate(model, %{columns: data, count: n, windows: windows}, opts \\ []) do
    opts = Keyword.validate!(opts, direction: :ab, columns: [], schedule: nil)
    outputs = outputs(model)
    keys = if opts[:columns] == :all, do: outputs, else: opts[:columns]

    unless is_list(keys) and Enum.uniq(keys) == keys and Enum.all?(keys, &(&1 in outputs)),
      do: raise(ArgumentError, "invalid output columns")

    ids = Enum.map(keys, fn k -> Enum.find_index(outputs, &(&1 == k)) end)

    buffers =
      for key <- columns(model, opts[:direction]) do
        buf = Map.fetch!(data, key)

        unless is_integer(n) and n > 0 and byte_size(buf) == 8 * n,
          do: raise(ArgumentError, "invalid column length")

        buf
      end

    <<first::float-native, _::binary>> = hd(buffers)
    <<last::float-native>> = binary_part(hd(buffers), 8 * (n - 1), 8)

    {intervals, _} =
      Enum.map_reduce(windows, first, fn w, prev ->
        s = number(w.start_s, :start_s, prev, last)
        e = number(w.end_s, :end_s, s, last)

        case {w.status, w.usable_start_s} do
          {:too_short, nil} ->
            {{e, e}, e}

          {status, t} when status in [:retained, :acquired] and t < e ->
            {{number(t, :usable_start_s, s, e), e}, e}

          _ ->
            raise ArgumentError, "invalid acquisition interval"
        end
      end)

    {out, results, _} =
      Native.evaluate(
        model.native,
        buffers,
        intervals,
        ids,
        if(opts[:schedule], do: Cloud.intervals(opts[:schedule]))
      )

    %{
      count: n,
      manifest: keys,
      columns: Map.new(Enum.zip(keys, out)),
      windows: Enum.zip_with(windows, results, &summary/2)
    }
  end

  defp summary(w, result) do
    segments = for {a, b, r} <- result.segments, do: Capacity.segment(a, b, r)
    seconds = Enum.reduce(segments, 0.0, fn s, t -> t + (s["ends_at_s"] - s["starts_at_s"]) end)
    duration = if w.usable_start_s, do: w.end_s - w.usable_start_s, else: 0

    Map.merge(w, result)
    |> Map.merge(%{
      segments: segments,
      supported_bits: Capacity.supported_bits(segments),
      closed_s: seconds,
      availability: if(duration > 0, do: seconds / duration, else: 0.0),
      expected_availability: if(duration > 0, do: result.expected_s / duration, else: 0.0)
    })
  end
end
