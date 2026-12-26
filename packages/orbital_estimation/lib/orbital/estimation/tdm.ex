defmodule Orbital.Estimation.Tdm do
  @moduledoc """
  Import a decoded sequential tracking segment into station observations.
  Supply the tracked spacecraft name, a map of station names to SurfaceSite or StationMotion.Site,
  and one-sigma noise by observation kind in the source observable's units.
  """
  alias Orbital.Ccsds.Tdm, as: Codec
  alias Orbital.Ccsds.Tdm.Segment
  alias Orbital.Estimation.Station
  alias Orbital.Foundation.{Frame, SurfaceSite, Arguments}
  @c 299_792.458
  @rad :math.pi() / 180
  @ancillary ~w(MAG RCS CARRIER_POWER PC_N0 PR_N0 TEMPERATURE RHUMIDITY)
  @weather %{"PRESSURE" => :pressure_hpa, "TROPO_DRY" => :dry_m, "TROPO_WET" => :wet_m}
  @corrections ~w(CORRECTION_RANGE CORRECTION_DOPPLER CORRECTION_ANGLE_1 CORRECTION_ANGLE_2)

  def measurements(%Segment{} = seg, stations, opts) when is_map(stations) and is_list(opts) do
    tr = Codec.tracking(seg)

    with true <- Keyword.keyword?(opts),
         :ok <- validate(tr),
         {:ok, path, site, delay} <- path(tr, stations, opts[:spacecraft]),
         {:ok, tx} <- transmitter(path, tr, stations, opts[:spacecraft]),
         {:ok, profile, ratio} <- radio(seg, tr, opts),
         {:ok, atmosphere} <- weather(seg, opts[:atmosphere] || %{}, opts[:time_options] || []),
         ctx = %{
           seg: seg,
           tr: tr,
           path: path,
           site: site,
           tx: tx,
           profile: profile,
           ratio: ratio,
           delay: delay,
           opts: opts,
           atm: atmosphere
         },
         {:ok, result, []} <- rows(seg.observations, ctx) do
      {:ok, Enum.reverse(result)}
    else
      {:ok, _, _} -> {:error, :unpaired_angle}
      false -> {:error, :invalid_tdm_options}
      err -> err
    end
  end

  defp validate(tr) do
    unknown = Map.keys(tr.corrections) -- @corrections

    cond do
      tr.mode not in [nil, :sequential] ->
        {:error, {:unsupported_mode, tr.mode}}

      unknown != [] ->
        {:error, {:unsupported_correction, hd(Enum.sort(unknown))}}

      map_size(tr.corrections) > 0 and is_nil(tr.corrections_applied) ->
        {:error, :unspecified_corrections_applied}

      true ->
        :ok
    end
  end

  defp path(tr, stations, sc) do
    case tr.path do
      [a, b] when a != b ->
        endpoints(tr, stations, sc, a, b, :downlink, tr.transmit_delays[a] + tr.receive_delays[b])

      [a, b, a] when a != b ->
        endpoints(
          tr,
          stations,
          sc,
          b,
          a,
          :two_way,
          tr.transmit_delays[a] + tr.receive_delays[b] + tr.transmit_delays[b] +
            tr.receive_delays[a]
        )

      [a, b, c] when a != b and b != c and a != c and is_map_key(tr.participants, c) ->
        endpoints(
          tr,
          stations,
          sc,
          b,
          c,
          :three_way,
          tr.transmit_delays[a] + tr.receive_delays[b] + tr.transmit_delays[b] +
            tr.receive_delays[c]
        )

      _ ->
        {:error, {:unsupported_path, tr.path}}
    end
  end

  defp transmitter(:three_way, tr, stations, sc) do
    [a, b, _] = tr.path
    with {:ok, _, site, _} <- endpoints(tr, stations, sc, b, a, :three_way, 0), do: {:ok, site}
  end

  defp transmitter(_, _, _, _), do: {:ok, nil}

  defp endpoints(tr, stations, sc, sat, ground, kind, delay) do
    name = tr.participants[ground]

    cond do
      !is_binary(sc) ->
        {:error, :spacecraft_name_required}

      !Codec.same_participant?(tr.participants[sat], sc) ->
        {:error, {:unknown_participant, tr.participants[sat]}}

      true ->
        case Enum.find(stations, fn {id, _} -> Codec.same_participant?(id, name) end) do
          {_, %Orbital.Astro.StationMotion.Site{} = site} -> {:ok, kind, site, delay}
          {_, %SurfaceSite{} = site} -> {:ok, kind, site, delay}
          _ -> {:error, {:unknown_participant, name}}
        end
    end
  end

  @doc "Read a station calibration segment (including standalone zenith-delay tables)."
  def atmosphere(%Segment{} = seg, opts \\ []) do
    case Enum.find(seg.observations, fn {k, _, _} ->
           not Map.has_key?(@weather, k) and k not in @ancillary
         end) do
      nil -> weather(seg, %{}, opts)
      {k, _, _} -> {:error, {:unsupported_observable, k}}
    end
  end

  defp weather(seg, base, opts) do
    series =
      Enum.reduce_while(seg.observations, {:ok, %{}}, fn
        {key, text, value}, {:ok, acc} when is_map_key(@weather, key) ->
          case Codec.to_epoch(seg, text) do
            {:ok, t} ->
              {:cont, {:ok, Map.update(acc, @weather[key], [{t, value}], &[{t, value} | &1])}}

            err ->
              {:halt, err}
          end

        _, acc ->
          {:cont, acc}
      end)

    with {:ok, values} <- series do
      Enum.reduce_while(values, {:ok, base}, fn {key, rev}, {:ok, acc} ->
        case Station.Atmosphere.series(Enum.reverse(rev), opts) do
          {:ok, table} -> {:cont, {:ok, Map.put(acc, key, table)}}
          err -> {:halt, err}
        end
      end)
      |> case do
        {:ok, a} when map_size(a) == 0 -> {:ok, nil}
        other -> other
      end
    end
  end

  @doc "Read a standalone slant TEC series in TECU."
  def stec(%Segment{} = seg, opts \\ []) do
    with {:ok, points} <- series(seg, "STEC", :only),
         {:ok, table} <- Station.Atmosphere.series(points, opts),
         do: {:ok, {:stec, table}}
  end

  defp series(seg, key, mode) do
    Enum.reduce_while(seg.observations, {:ok, []}, fn
      {^key, text, x}, {:ok, acc} ->
        case Codec.to_epoch(seg, text) do
          {:ok, t} -> {:cont, {:ok, [{t, x} | acc]}}
          err -> {:halt, err}
        end

      {k, _, _}, acc ->
        if mode == :only, do: {:halt, {:error, {:unsupported_observable, k}}}, else: {:cont, acc}
    end)
    |> case do
      {:ok, points} -> {:ok, Enum.reverse(points)}
      err -> err
    end
  end

  @doc "Prepare a carrier profile from the indexed transmitter's TDM rows."
  def frequency_profile(seg, index, opts \\ []) do
    with {:ok, fs} <- series(seg, "TRANSMIT_FREQ_#{index}", :mixed),
         {:ok, rs} <- series(seg, "TRANSMIT_FREQ_RATE_#{index}", :mixed) do
      Station.Frequency.new(fs, rs, opts)
    end
  end

  defp radio(seg, tr, opts) do
    index = hd(tr.path)
    keys = ["TRANSMIT_FREQ_#{index}", "TRANSMIT_FREQ_RATE_#{index}"]
    tx = Enum.any?(seg.observations, fn {k, _, _} -> k in keys end)

    bad =
      Enum.find(seg.observations, fn {k, _, _} ->
        String.starts_with?(k, "TRANSMIT_FREQ") and k not in keys
      end)

    supplied = opts[:frequency_profile] || opts[:uplink_hz]

    cond do
      bad ->
        {:error, :wrong_transmitter}

      (tx and supplied != nil) or (opts[:frequency_profile] != nil and opts[:uplink_hz] != nil) ->
        {:error, :duplicate_frequency_profile}

      true ->
        profile =
          if tx,
            do: frequency_profile(seg, index, time_options: opts[:time_options] || []),
            else: {:ok, supplied}

        with {:ok, f} <- profile,
             {:ok, ratio} <- turnaround(tr, opts[:turnaround]),
             do: {:ok, f, ratio}
    end
  end

  defp turnaround(tr, icd) do
    a = tr.turnaround_numerator
    b = tr.turnaround_denominator
    meta = if a != nil or b != nil, do: {a, b}

    cond do
      not Enum.all?([meta, icd], fn
        nil -> true
        {x, y} when is_integer(x) and x > 0 and is_integer(y) and y > 0 -> true
        _ -> false
      end) ->
        {:error, :invalid_turnaround}

      tr.path_type == :one_way and (meta != nil or icd != nil) ->
        {:error, :unexpected_turnaround}

      meta != nil and icd != nil and a * elem(icd, 1) != b * elem(icd, 0) ->
        {:error, :conflicting_turnaround}

      true ->
        {:ok, meta || icd}
    end
  end

  defp rows(obs, c) do
    Enum.reduce_while(obs, {:ok, [], %{}}, fn {key, text, val}, {:ok, acc, pairs} ->
      case record(key, text, val, c, pairs) do
        {:ok, nil, p} -> {:cont, {:ok, acc, p}}
        {:ok, o, p} -> {:cont, {:ok, [o | acc], p}}
        err -> {:halt, err}
      end
    end)
    |> case do
      {:ok, ms, p} -> {:ok, ms, Map.keys(p)}
      err -> err
    end
  end

  defp record(k, _, _, _, p) when k in @ancillary or is_map_key(@weather, k), do: {:ok, nil, p}

  defp record("TRANSMIT_FREQ" <> _, _, _, _, p), do: {:ok, nil, p}

  defp record("RECEIVE_FREQ_" <> index, text, value, c, p) do
    sky = value + c.tr.freq_offset

    cond do
      index != to_string(List.last(c.tr.path)) ->
        {:error, :wrong_receiver}

      sky <= 0 ->
        {:error, :nonpositive_sky_frequency}

      true ->
        with {:ok, t} <- Codec.to_epoch(c.seg, text),
             :ok <- interval(:integrated_rate, c.tr),
             :ok <- interval_reference(:integrated_rate, c.tr, c.opts),
             {:ok, o} <-
               build(c, :integrated_frequency, t, [sky], 1,
                 path: c.path,
                 interval: c.tr.integration_interval,
                 reference: c.tr.integration_ref || c.opts[:integration_ref]
               ) do
          {:ok, o, p}
        end
    end
  end

  defp record(k, _, _, %{tr: %{timetag_ref: :transmit}}, _) when k in ["ANGLE_1", "ANGLE_2"],
    do: {:error, :unsupported_transmit_tag}

  defp record(k, t, v, c, p) when k in ["ANGLE_1", "ANGLE_2"] do
    with {:ok, kind, frame} <- angle_type(c.tr),
         {:ok, epoch} <- Codec.to_epoch(c.seg, t) do
      v = (v + correction(c.tr, "CORRECTION_" <> k)) * @rad

      case Map.pop(p, epoch) do
        {nil, _} ->
          {:ok, nil, Map.put(p, epoch, {k, v})}

        {{^k, _}, _} ->
          {:error, :duplicate_angle_component}

        {{_, other}, rest} ->
          vals = if k == "ANGLE_1", do: [v, other], else: [other, v]

          with {:ok, o} <- build(c, kind, epoch, vals, @rad, reference_frame: frame),
               do: {:ok, o, rest}
      end
    end
  end

  defp record(k, t, v, c, p) when k in ["RANGE", "DOPPLER_INSTANTANEOUS", "DOPPLER_INTEGRATED"] do
    kind =
      case k do
        "RANGE" -> :range
        "DOPPLER_INSTANTANEOUS" -> :range_rate
        _ -> :integrated_rate
      end

    with {:ok, epoch} <- Codec.to_epoch(c.seg, t),
         :ok <- scaling(c),
         {:ok, unit} <- unit(kind, c),
         :ok <- interval(kind, c.tr),
         :ok <- interval_reference(kind, c.tr, c.opts) do
      opts = [
        path: c.path,
        scaling: if(c.path != :downlink, do: c.opts[:scaling]),
        interval: c.tr.integration_interval,
        reference: c.tr.integration_ref || c.opts[:integration_ref],
        modulus: c.tr.range_modulus * unit
      ]

      value =
        if kind == :range do
          f = if c.path != :downlink and c.opts[:scaling] == :half, do: 0.5, else: 1
          (v + correction(c.tr, "CORRECTION_RANGE")) * unit - f * @c * c.delay
        else
          v + correction(c.tr, "CORRECTION_DOPPLER")
        end

      with {:ok, o} <- build(c, kind, epoch, [value], unit, opts), do: {:ok, o, p}
    end
  end

  defp record(k, _, _, _, _), do: {:error, {:unsupported_observable, k}}

  defp scaling(%{path: path, opts: opts}) when path != :downlink do
    if opts[:scaling] in [:half, :round_trip], do: :ok, else: {:error, :two_way_scaling_required}
  end

  defp scaling(_), do: :ok

  defp interval(:integrated_rate, %{integration_interval: i}) when not is_number(i) or i <= 0,
    do: {:error, :invalid_integration_interval}

  defp interval(_, _), do: :ok

  defp interval_reference(:integrated_rate, %{integration_ref: nil}, opts) do
    if opts[:integration_ref] in [:start, :middle, :end],
      do: :ok,
      else: {:error, :integration_reference_required}
  end

  defp interval_reference(_, _, _), do: :ok
  defp unit(:range, %{tr: %{range_units: :s}}), do: {:ok, @c}

  defp unit(:range, %{tr: %{range_units: :ru}, opts: opts}) do
    r = opts[:km_per_ru]

    if Arguments.finite_number?(r) and r > 0,
      do: {:ok, r},
      else: {:error, :ru_conversion_required}
  end

  defp unit(_, _), do: {:ok, 1}
  defp angle_type(%{angle_type: :azel}), do: {:ok, :azel, nil}

  defp angle_type(%{angle_type: :radec, reference_frame: "EME2000"}),
    do: {:ok, :radec, Frame.earth_inertial_j2000()}

  defp angle_type(%{angle_type: :radec, reference_frame: "GCRF"}), do: {:ok, :radec, Frame.gcrf()}

  defp angle_type(%{angle_type: :radec, reference_frame: f}),
    do: {:error, {:unsupported_reference_frame, f}}

  defp angle_type(tr), do: {:error, {:unsupported_angle_type, tr.angle_type}}
  defp correction(%{corrections_applied: false, corrections: cs}, k), do: Map.get(cs, k, 0)
  defp correction(_, _), do: 0

  defp build(c, k, t, vs, unit, opts) do
    sig = c.opts[:noise] && c.opts[:noise][k]
    ss = if is_number(sig), do: List.duplicate(sig, length(vs)), else: sig

    if is_list(ss) and length(ss) == length(vs) and
         Enum.all?(ss, &(Arguments.finite_number?(&1) and &1 > 0)) do
      cov =
        for {s, i} <- Enum.with_index(ss),
            do: List.replace_at(List.duplicate(0, length(vs)), i, s * unit * (s * unit))

      common = [atmosphere: c.atm, refraction: c.opts[:refraction] || false]

      path =
        if k in [:azel, :radec],
          do: [],
          else: [
            tag: c.tr.timetag_ref || :receive,
            transmitter: c.tx,
            transmit_atmosphere: c.opts[:transmit_atmosphere]
          ]

      radio =
        if k == :integrated_frequency or (k not in [:azel, :radec] and c.opts[:ionosphere] != nil) do
          [
            uplink_hz: c.profile,
            turnaround: c.ratio,
            ionosphere: c.opts[:ionosphere],
            carrier_hz: c.opts[:carrier_hz]
          ]
        else
          []
        end

      o = Station.new(k, c.site, t, vs, cov, common ++ path ++ radio ++ opts)
      with :ok <- if(radio == [], do: :ok, else: Station.valid_carrier(o)), do: {:ok, o}
    else
      {:error, {:noise_required, k}}
    end
  end
end
