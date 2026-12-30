defmodule Orbital.Astro.EarthOrientation.Series do
  @moduledoc """
  An immutable daily Earth-orientation snapshot. Query times are bracketed in elapsed TAI
  seconds, including the extra SI second on a positive UTC leap day.
  Select `format: :finals1980` for the USNO finals product with IAU 1980
  dψ/dε. The default `:finals2000a` file carries dX/dY in the same columns.
  The two formats cannot be distinguished by field widths.
  """
  alias Orbital.Astro.EarthOrientation.{C04, Finals2000A, Parameters, Subdaily, Uncertainty}
  alias Orbital.Astro.InputIntegrity
  alias Orbital.Foundation.{Epoch, LeapSeconds, Utc}

  @products %{
    finals2000a: {"iers.eop.finals2000a", "IERS finals2000A"},
    finals1980: {"iers.eop.finals1980", "IERS finals (IAU 1980)"},
    eop_c04: {"iers.eop.c04", "IERS EOP 20 C04"}
  }
  @as2r :math.pi() / 648_000
  @day 86_400
  @compile {:inline, stencil: 5, lod_stencil: 3, at: 3, tai_day: 2, utc_day: 1}
  @enforce_keys [:first_mjd, :last_mjd, :columns, :provenance]
  defstruct @enforce_keys ++ [:subdaily, :dataset, :sigmas, :leap_seconds, :packed_days]

  def from_file(path, identity, opts \\ []) do
    with {:ok, %{bytes: bytes, evidence: evidence}} <-
           InputIntegrity.verify_file(path, identity, consumer: "earth_orientation"),
         do: parse_snapshot(bytes, opts, evidence["actual_sha256"])
  end

  def parse(bytes, opts \\ []) when is_binary(bytes) and is_list(opts) do
    parse_snapshot(bytes, opts, Orbital.Artifact.Encoding.sha256_hex(bytes))
  end

  @doc false
  def parse_snapshot(bytes, opts, sha256) do
    format = Keyword.get(opts, :format, :finals2000a)
    set = Keyword.get(opts, :column_set, if(format == :eop_c04, do: :c04, else: :bulletin_a))
    leaps = opts[:leap_seconds]
    retrieved = Keyword.get(opts, :retrieved_on)

    with true <-
           (is_nil(retrieved) or is_struct(retrieved, Date)) and
             (is_nil(leaps) or is_struct(leaps, LeapSeconds.Handle)),
         {:ok, components} <- Subdaily.select(Keyword.get(opts, :subdaily, Subdaily.default())),
         {:ok, rows, extra} <- read_rows(bytes, format, set, leaps),
         :ok <- continuous(rows) do
      {first, _} = hd(rows)
      {last, _} = List.last(rows)
      columns = for i <- 0..9, do: List.to_tuple(Enum.map(rows, fn {_, row} -> elem(row, i) end))

      groups =
        for {name, i} <- [ut1: 6, polar_motion: 7, celestial_pole: 8, lod: 5], into: %{} do
          runs =
            rows
            |> Enum.chunk_by(fn {_, r} -> group_status(r, i) end)
            |> Enum.map(fn group ->
              {start, r} = hd(group)
              {stop, _} = List.last(group)
              %{status: group_status(r, i), first_mjd: start, last_mjd: stop}
            end)

          {name, runs}
        end

      {kind, source} = Map.fetch!(@products, format)

      groups =
        if format == :finals1980 do
          Map.merge(groups, %{
            fk5_pole: groups.celestial_pole,
            celestial_pole: [%{first_mjd: first, last_mjd: last, status: :absent}]
          })
        else
          groups
        end

      provenance = %{
        subdaily: Subdaily.describe(components),
        format: format,
        column_set: set,
        sha256: sha256,
        retrieved_on: retrieved,
        coverage_mjd: [first, last],
        groups: groups,
        forecast_start_mjd:
          Map.new(groups, fn {group, runs} -> {group, forecast_start(runs)} end),
        derivations: %{missing_lod: :negative_ut1_tai_slope, absent_celestial_pole: :zero_offset},
        leap_table: LeapSeconds.provenance(leaps),
        beyond_leap_table_expiry: utc_day(last) >= LeapSeconds.expiry(leaps),
        interpolation: :centered_lagrange_or_linear
      }

      series = %__MODULE__{
        subdaily: components,
        leap_seconds: leaps,
        sigmas: extra.sigmas,
        first_mjd: first,
        last_mjd: last,
        dataset:
          Orbital.Artifact.Dataset.new!(%{
            "kind" => kind,
            "sha256" => sha256,
            "byte_count" => byte_size(bytes),
            "source" => source,
            "provenance" =>
              Map.reject(
                %{
                  "subdaily" =>
                    Map.new(provenance.subdaily, fn {k, v} -> {Atom.to_string(k), v} end),
                  "coverage_mjd" => [first, last],
                  "file_span" => extra[:file_span],
                  "retrieved_on" => retrieved && Date.to_iso8601(retrieved)
                },
                fn {_, v} -> is_nil(v) end
              )
          }),
        columns: List.to_tuple(columns),
        provenance: provenance
      }

      days = pack_days(series)

      if ordered_days?(days),
        do: {:ok, %{series | packed_days: days}},
        else: {:error, :invalid_day_order}
    else
      false -> {:error, :invalid_series_options}
      error -> error
    end
  end

  # Frame and access batches borrow these exact bytes without rescanning.
  # Match both binary64 partition keys in orbital_orientation.
  @doc false
  def ordered_days?(days) when is_binary(days) and days != <<>> do
    ordered_days?(days, nil, nil)
  rescue
    ArithmeticError -> false
  end

  def ordered_days?(_), do: false

  defp ordered_days?(<<>>, _, _), do: true

  defp ordered_days?(
         <<utc::float-native, offset::float-native, _::binary-size(64), rest::binary>>,
         previous_utc,
         previous_tai
       ) do
    tai = utc + offset

    (is_nil(previous_utc) or (utc > previous_utc and tai > previous_tai)) and
      ordered_days?(rest, utc, tai)
  end

  defp ordered_days?(_, _, _), do: false

  # One row per UTC midnight. Low bits select the interpolation method.
  # Higher bits of the UT1 flag reject the node (2) or following interval (4).
  defp pack_days(s) do
    last = s.last_mjd - s.first_mjd

    for i <- 0..last, into: <<>> do
      b = min(i + 1, last)

      flags =
        for g <- 6..8 do
          if i < b and elem(stencil(s, g, i, b, i > 0 and b < last), 1) == :cubic, do: 1, else: 0
        end

      [ut, pm, cp] = flags
      {_, _, lod_source} = lod(s, i, i, tai_day(s, i))
      rate_support = (i > 0 and observed?(s, i - 1)) or (i < last and observed?(s, i + 1))
      node = if observed?(s, i) and lod_source == :observed and rate_support, do: 0, else: 2
      # On an open interval both published and derived LOD use the two
      # UT1 statuses (lod/4). The bracket itself supplies the rate stencil.
      # Only a node needs the separate adjacent-interval check above.
      interval = if observed?(s, i) and observed?(s, b), do: 0, else: 4

      {dx, dy} =
        if s.provenance.format == :finals1980, do: {0, 0}, else: {at(s, 3, i), at(s, 4, i)}

      for v <- [
            utc_day(s.first_mjd + i),
            at(s, 9, i),
            at(s, 0, i),
            at(s, 1, i),
            at(s, 2, i),
            dx,
            dy,
            ut + node + interval,
            pm,
            cp
          ],
          into: <<>>,
          do: <<v::float-native>>
    end
  end

  # A one-second discontinuity in UT1-TAI indicates inconsistent leap histories.
  defp continuous([{day, a} | [{next, b} | _] = rest]) do
    if next == day + 1 and abs(elem(a, 0) - elem(b, 0)) > 0.5,
      do: {:error, {:leap_table_eop_mismatch, next}},
      else: continuous(rest)
  end

  defp continuous(_), do: :ok

  defp read_rows(bytes, format, set, leaps)
       when format in [:finals2000a, :finals1980] and set in [:bulletin_a, :bulletin_b] do
    Finals2000A.parse(bytes, set, leaps)
  end

  defp read_rows(bytes, :eop_c04, :c04, leaps), do: C04.parse(bytes, leaps)
  defp read_rows(_, _, _, _), do: {:error, :invalid_series_options}

  defp group_status(row, 5), do: if(is_nil(elem(row, 5)), do: :derived, else: elem(row, 6))
  defp group_status(row, index), do: elem(row, index)

  defp forecast_start(runs) do
    case runs |> Enum.reject(&(&1.status == :absent)) |> List.last() do
      %{status: :predicted, first_mjd: day} -> day
      _ -> nil
    end
  end

  def check_age(
        %__MODULE__{provenance: %{retrieved_on: %Date{} = retrieved}},
        %Date{} = as_of,
        limit
      )
      when is_integer(limit) and limit >= 0 do
    case Date.diff(as_of, retrieved) do
      age when age < 0 -> {:error, :snapshot_from_future}
      age when age > limit -> {:error, {:stale_earth_orientation, age}}
      _ -> :ok
    end
  end

  def check_age(_, _, _), do: {:error, :invalid_snapshot_age_policy}

  @doc "Summarize the published samples bracketing a closed request span, without sampling the trajectory."
  def span(%__MODULE__{} = series, first, last) do
    with {:ok, start_tai} <- to_tai(series, first),
         {:ok, stop_tai} <- to_tai(series, last),
         {:ok, start_utc} <- Utc.from_tai(start_tai, series.leap_seconds),
         {:ok, stop_utc} <- Utc.from_tai(stop_tai, series.leap_seconds) do
      first_day = start_utc.day
      last_day = stop_utc.day
      start = civil_mjd(start_utc, series.leap_seconds)
      stop = civil_mjd(stop_utc, series.leap_seconds)

      end_node =
        if stop_utc.second == 0 and stop_utc.femtoseconds == 0,
          do: last_day,
          else: last_day + 1

      cond do
        Epoch.compare(start_tai, stop_tai) == :gt ->
          {:error, :invalid_orientation_span}

        first_day < series.first_mjd or end_node > series.last_mjd ->
          outside(series)

        true ->
          counts =
            Map.new(series.provenance.groups, fn {group, runs} ->
              by_status =
                Enum.reduce(runs, %{}, fn run, acc ->
                  n = min(end_node, run.last_mjd) - max(first_day, run.first_mjd) + 1
                  if n > 0, do: Map.update(acc, run.status, n, &(&1 + n)), else: acc
                end)

              {group, by_status}
            end)

          leads =
            for {_, forecast} <- series.provenance.forecast_start_mjd,
                is_integer(forecast),
                stop >= forecast,
                do: stop - forecast

          {:ok,
           %{
             requested_utc_mjd: [start, stop],
             bracket_node_status_counts: counts,
             max_prediction_lead_days: Enum.max(leads, fn -> 0.0 end)
           }}
      end
    end
  end

  # Series uses only post-1971 nodes, where the offset is constant within
  # each day. A UTC quasi-MJD spans one unit even on a long or short day.
  defp civil_mjd(u, h) do
    midnight = trunc(utc_day(u.day))

    length =
      @day + LeapSeconds.tai_minus_utc(midnight + @day, h) -
        LeapSeconds.tai_minus_utc(midnight, h)

    u.day + (u.second + u.femtoseconds / 1.0e15) / length
  end

  @doc "Count predicted bracketing nodes needed by a union of closed TAI spans."
  def prediction_support(%__MODULE__{} = s, spans) do
    first_t = tai_day(s, 0)
    final = s.last_mjd - s.first_mjd
    last_t = tai_day(s, final)

    if Enum.all?(spans, fn {a, b} -> first_t <= a and a <= b and b <= last_t end) do
      brackets =
        Enum.map(Enum.sort(spans), fn {start, stop} ->
          {left, _} = bracket(s, start)
          {a, b} = bracket(s, stop)

          mjd =
            s.first_mjd + a +
              if(a == b, do: 0, else: (stop - tai_day(s, a)) / (tai_day(s, b) - tai_day(s, a)))

          # At an exact missing LOD node the sampler differentiates adjacent UT1 samples.
          lod_left = if left == final and is_nil(at(s, 5, left)), do: left - 1, else: left
          lod_right = if a == b and b < final and is_nil(at(s, 5, b)), do: b + 1, else: b

          {{left + s.first_mjd, b + s.first_mjd},
           {lod_left + s.first_mjd, lod_right + s.first_mjd}, mjd}
        end)

      {:ok,
       Map.new(s.provenance.groups, fn {group, runs} ->
         # Published LOD uses the UT1 flag; a derived LOD uses both slope nodes' UT1 flags.
         runs = if group == :lod, do: s.provenance.groups.ut1, else: runs

         intervals =
           Enum.map(brackets, fn {regular, lod, stop} ->
             {a, b} = if group == :lod, do: lod, else: regular
             {a, b, stop}
           end)

         {group, predicted_runs(runs, intervals)}
       end)}
    else
      outside(s)
    end
  end

  defp predicted_runs(runs, intervals) do
    for %{status: :predicted} = run <- runs, reduce: %{count: 0, max_lead_days: 0.0} do
      total ->
        {count, lead, _} =
          Enum.reduce(intervals, {0, 0.0, run.first_mjd - 1}, fn interval, acc ->
            count_support(run, interval, acc)
          end)

        %{count: total.count + count, max_lead_days: max(total.max_lead_days, lead)}
    end
  end

  defp count_support(run, {first, last, stop_mjd}, {count, lead, counted_through} = acc) do
    left = max(first, run.first_mjd)
    right = min(last, run.last_mjd)

    if left <= right do
      new_nodes = max(0, right - max(counted_through, left - 1))
      # The open interval after the last predicted node still interpolates from it.
      last_use = min(stop_mjd, run.last_mjd + 1)
      {count + new_nodes, max(lead, last_use - run.first_mjd), max(right, counted_through)}
    else
      acc
    end
  end

  @doc "Resolve an epoch on the continuous TAI axis. UT1 uses the interpolated UT1−TAI."
  def to_tai(%__MODULE__{} = s, %Epoch{scale: :ut1} = epoch) do
    ut = Epoch.to_seconds(epoch)
    last = s.last_mjd - s.first_mjd
    first_t = tai_day(s, 0)
    last_t = tai_day(s, last)

    if ut < first_t + offset(s, first_t) or ut > last_t + offset(s, last_t) do
      outside(s)
    else
      seed = min(max(ut - at(s, 0, 0), first_t), last_t)

      t =
        Enum.reduce(1..3, seed, fn _, t ->
          min(max(ut - offset(s, t), first_t), last_t)
        end)

      # Reverse the same split UTC + DUT1 used by Epoch.convert. Combining
      # the leap offset with DUT1 first can put a node a few fs outside its
      # closed interval or select the wrong one-sided derivative.
      {i, _} = bracket(s, t)
      leap = at(s, 9, i)
      dut1 = daily_offset(s, t) + leap + correction(s, t)
      {:ok, epoch |> Map.put(:scale, :tai) |> Epoch.add(-dut1) |> Epoch.add(leap)}
    end
  end

  def to_tai(%__MODULE__{} = s, epoch),
    do: Epoch.convert(epoch, :tai, LeapSeconds.options(s.leap_seconds))

  defp offset(s, t), do: daily_offset(s, t) + correction(s, t)

  defp daily_offset(s, t) do
    {a, b} = bracket(s, t)
    {_, m} = method(s, 6, a, b, a > 0 and b < s.last_mjd - s.first_mjd)
    {base, _} = pair(s, 0, a, m, weights(s, a, b, t, false))
    base
  end

  defp correction(s, t) do
    {{_, _, du}, _} = Subdaily.evaluate(s.subdaily, t + 32.184)
    du
  end

  def sample(s, epoch, policy \\ :allow)

  def sample(%__MODULE__{} = s, %Epoch{} = epoch, policy) when policy in [:allow, :reject] do
    lookup(s, epoch, policy, :sample, nil)
  end

  def sample(_, _, _), do: {:error, :invalid_eop_query}

  @doc "Query the rotation parameters without allocating a diagnostic record."
  def parameters(%__MODULE__{} = s, %Epoch{} = epoch, policy) when policy in [:allow, :reject],
    do: lookup(s, epoch, policy, :state, nil)

  @doc false
  def lookup(s, epoch, policy, mode, table) do
    with {:ok, tai} <- to_tai(s, epoch),
         t = Epoch.to_seconds(tai),
         last = tai_day(s, s.last_mjd - s.first_mjd),
         true <-
           tai.seconds >= tai_day(s, 0) and
             (tai.seconds < last or (tai.seconds == last and tai.femtoseconds == 0)),
         {a, node} = bracket(s, tai.seconds),
         b = if(a == node and tai.femtoseconds != 0, do: a + 1, else: node) do
      interior = a > 0 and b < s.last_mjd - s.first_mjd
      {us, um} = method(s, 6, a, b, interior)
      {ps, pm} = method(s, 7, a, b, interior)
      {cs, cm} = method(s, 8, a, b, interior)
      {lod, ls, lod_source} = lod(s, a, b, t)

      if policy == :reject and
           {us, ps, cs, lod_source} != {:observed, :observed, :observed, :observed} do
        {:error, {:observed_eop_required, status(s, us, ps, cs, ls, lod_source)}}
      else
        {{cx, cy, cu}, {rx, ry, ru}} =
          Subdaily.sample(s.subdaily, table, t + 32.184, mode != :position)

        with {:ok, i, {mu, mp, mc}} <- interval(s, a, b, policy, mode, {um, pm, cm}),
             w = weights(s, i, if(mu == :node, do: i, else: i + 1), t, mode != :position),
             {ut, du} = pair(s, 0, i, mu, w),
             {xp, vx} = pair(s, 1, i, mp, w),
             {yp, vy} = pair(s, 2, i, mp, w),
             {dx, ox} = pair(s, 3, i, mc, w),
             {dy, oy} = pair(s, 4, i, mc, w),
             # A one-sided slope must never replace the published node value.
             {ut, xp, yp, dx, dy} =
               if(a == b,
                 do: {at(s, 0, a), at(s, 1, a), at(s, 2, a), at(s, 3, a), at(s, 4, a)},
                 else: {ut, xp, yp, dx, dy}
               ),
             leap = at(s, 9, a),
             dut = ut + leap + cu,
             true <- abs(dut) < 0.9 do
          stencil =
            if mode == :sample,
              do: %{first_mjd: s.first_mjd + i, ut1: mu, polar_motion: mp, celestial_pole: mc}

          supplied = %{
            ut1_utc_s: dut,
            xp_arcsec: xp + cx,
            yp_arcsec: yp + cy,
            dx_mas: dx,
            dy_mas: dy,
            lod_s: lod
          }

          params = %Parameters{
            supplied: supplied,
            leap_seconds: s.leap_seconds,
            ut1_tai: {-leap, dut},
            xp_rad: (xp + cx) * @as2r,
            yp_rad: (yp + cy) * @as2r,
            dx_rad: dx * (@as2r / 1000),
            dy_rad: dy * (@as2r / 1000),
            subdaily: s.subdaily,
            ut1_rate: if(mode == :position, do: -lod / 86400, else: du + ru),
            pole_rates:
              if(mode == :position,
                do: {0.0, 0.0, 0.0, 0.0},
                else:
                  {(vx + rx) * @as2r, (vy + ry) * @as2r, ox * (@as2r / 1000), oy * (@as2r / 1000)}
              )
          }

          params =
            if s.provenance.format == :finals1980, do: fk5_parameters(params, cs), else: params

          if mode == :sample do
            evidence = %{
              rate_stencil: stencil,
              rates: Parameters.rates(params),
              effective_lod_source: :ut1_tai_derivative,
              subdaily: s.provenance.subdaily,
              corrections: %{
                xp_arcsec: cx,
                yp_arcsec: cy,
                ut1_s: cu,
                xp_arcsec_s: rx,
                yp_arcsec_s: ry,
                ut1_s_s: ru
              },
              dataset_id: s.provenance.sha256,
              status: status(s, us, ps, cs, ls, lod_source),
              quality: if(us == ps and us == cs and us == ls, do: us, else: :mixed),
              bracket_mjd: {s.first_mjd + a, s.first_mjd + b},
              stencil: %{ut1: um, polar_motion: pm, celestial_pole: cm}
            }

            evidence =
              if s.provenance.format == :finals1980 do
                evidence
                |> Map.put(:format, :finals1980)
                |> Map.update!(:stencil, &fk5_stencil/1)
                |> Map.update!(:rate_stencil, &fk5_stencil/1)
              else
                evidence
              end

            {:ok, params, evidence}
          else
            {:ok, params}
          end
        else
          false -> {:error, :invalid_earth_orientation_parameters}
          error -> error
        end
      end
    else
      false ->
        outside(s)

      error ->
        error
    end
  end

  defp status(s, ut, pm, cp, lod, source) do
    flags = %{ut1: ut, polar_motion: pm, celestial_pole: cp, lod: lod, lod_source: source}

    if s.provenance.format == :finals1980,
      do: Map.merge(flags, %{celestial_pole: :absent, fk5_pole: cp}),
      else: flags
  end

  defp fk5_stencil(stencil) do
    {method, rest} = Map.pop!(stencil, :celestial_pole)
    Map.put(rest, :fk5_pole, method)
  end

  # Both finals files use the same columns. Bind the interpolated pair and
  # its slopes to the declared product before exposing parameters to callers.
  defp fk5_parameters(p, status) do
    {x, y, dp, de} = p.pole_rates
    base = Map.drop(p.supplied, [:dx_mas, :dy_mas])

    {inputs, pair} =
      if status == :absent do
        {base, nil}
      else
        {Map.merge(base, %{dpsi_mas: p.supplied.dx_mas, deps_mas: p.supplied.dy_mas}),
         {p.dx_rad, p.dy_rad, dp, de}}
      end

    %{
      p
      | supplied: inputs,
        dx_rad: 0.0,
        dy_rad: 0.0,
        pole_rates: {x, y, 0.0, 0.0},
        fk5: pair,
        pole_product: :finals1980
    }
  end

  defp method(s, g, a, a, _), do: {at(s, g, a), :node}
  defp method(s, g, a, b, interior), do: stencil(s, g, a, b, interior)

  defp interval(_, a, b, _, mode, methods) when a != b or mode == :position,
    do: {:ok, a, methods}

  defp interval(s, a, a, policy, _, _) do
    # Choose a whole interval for all groups. Cubic support is already restricted
    # to matching flags, so checking the adjacent endpoint suffices.
    last = s.last_mjd - s.first_mjd

    i =
      cond do
        a < last and (policy == :allow or observed?(s, a + 1)) -> a
        a > 0 and (policy == :allow or observed?(s, a - 1)) -> a - 1
        true -> nil
      end

    if i do
      interior = i > 0 and i + 1 < last
      methods = for g <- [6, 7, 8], do: elem(stencil(s, g, i, i + 1, interior), 1)
      {:ok, i, List.to_tuple(methods)}
    else
      {:error, :unavailable_eop_rate}
    end
  end

  defp observed?(s, i),
    do: at(s, 6, i) == :observed and at(s, 7, i) == :observed and at(s, 8, i) == :observed

  defp derivative_weights(x, u, v, z) do
    {(3 * x * x - 2 * (v + z) * x + v * z) / (u * (u - v) * (u - z)),
     (3 * x * x - 2 * (u + z) * x + u * z) / ((v - u) * v * (v - z)),
     (3 * x * x - 2 * (u + v) * x + u * v) / ((z - u) * z * (z - v))}
  end

  defp utc_day(day), do: (day - 51544.5) * @day
  defp at(s, column, i), do: elem(elem(s.columns, column), i)
  @doc false
  def tai_day(s, i), do: utc_day(s.first_mjd + i) + at(s, 9, i)

  defp outside(s),
    do: {:error, {:outside_coverage, :earth_orientation, {s.first_mjd, s.last_mjd}}}

  @doc false
  def bracket(s, t) do
    last = s.last_mjd - s.first_mjd
    i = min(last, floor((t - utc_day(s.first_mjd)) / @day))
    a = if t < tai_day(s, i), do: i - 1, else: i
    if t == tai_day(s, a), do: {a, a}, else: {a, a + 1}
  end

  defp weights(_, a, a, _, _), do: :node

  defp weights(s, a, b, t, rates?) do
    left = tai_day(s, a)
    right = tai_day(s, b)
    f = (t - left) / (right - left)

    if a == 0 or b == s.last_mjd - s.first_mjd do
      {f, nil, if(rates?, do: right - left), nil}
    else
      # All four abscissae are relative to the left bracket on the TAI axis.
      x = t - left
      u = tai_day(s, a - 1) - left
      v = right - left
      z = tai_day(s, b + 1) - left

      cubic =
        {x * (x - v) * (x - z) / (u * (u - v) * (u - z)),
         (x - u) * (x - v) * (x - z) / (-u * v * z),
         (x - u) * x * (x - z) / ((v - u) * v * (v - z)),
         (x - u) * x * (x - v) / ((z - u) * z * (z - v))}

      {f, cubic, if(rates?, do: right - left), if(rates?, do: derivative_weights(x, u, v, z))}
    end
  end

  # Keep orbital_orientation in sync. IlluminationBatchTest checks packed states byte for byte.
  defp pair(s, k, i, :node, _), do: {at(s, k, i), 0.0}

  defp pair(s, k, i, :linear, {f, _, h, _}) do
    a = at(s, k, i)
    diff = at(s, k, i + 1) - a
    {a + f * diff, if(h, do: diff / h, else: 0.0)}
  end

  defp pair(s, k, i, :cubic, {_, {w0, w1, w2, w3}, _, dw}) do
    a = at(s, k, i - 1)
    b = at(s, k, i)
    c = at(s, k, i + 1)
    d = at(s, k, i + 2)

    rate =
      case dw do
        nil -> 0.0
        {u, v, z} -> u * (a - b) + v * (c - b) + z * (d - b)
      end

    {w0 * a + w1 * b + w2 * c + w3 * d, rate}
  end

  def stencil(s, g, a, b, interior) do
    sa = at(s, g, a)
    sb = at(s, g, b)

    status =
      cond do
        sa == sb -> sa
        :absent in [sa, sb] -> :absent
        true -> :mixed
      end

    if interior and sa == sb and sa != :absent and at(s, g, a - 1) == sa and
         at(s, g, b + 1) == sa do
      {status, :cubic}
    else
      {status, :linear}
    end
  end

  @doc "Published standard errors at an integer MJD, in the value units. Missing fields are nil."
  def node_sigmas(s, mjd) when mjd in s.first_mjd..s.last_mjd//1,
    do: Uncertainty.node(s, mjd - s.first_mjd)

  @doc "Bounds on daily formal errors over closed TAI spans in seconds since J2000."
  def uncertainty(s, spans), do: Uncertainty.aggregate(s, spans)

  @doc "Pointwise formal-error bounds at one epoch."
  def uncertainty_at(s, epoch) do
    with {:ok, tai} <- to_tai(s, epoch) do
      t = Epoch.to_seconds(tai)
      uncertainty(s, [{t, t}])
    end
  end

  @doc false
  def lod_stencil(s, a, b) do
    case {at(s, 5, a), at(s, 5, b)} do
      {x, _} when a == b and is_number(x) -> :node
      {x, y} when is_number(x) and is_number(y) -> :linear
      _ -> min(a, s.last_mjd - s.first_mjd - 1)
    end
  end

  defp lod(s, a, b, t) do
    case lod_stencil(s, a, b) do
      :node ->
        {at(s, 5, a), at(s, 6, a), at(s, 6, a)}

      :linear ->
        x = at(s, 5, a)
        y = at(s, 5, b)
        status = if(at(s, 6, a) == at(s, 6, b), do: at(s, 6, a), else: :mixed)
        {x + (y - x) * (t - tai_day(s, a)) / (tai_day(s, b) - tai_day(s, a)), status, status}

      i ->
        status = if at(s, 6, i) == at(s, 6, i + 1), do: at(s, 6, i), else: :mixed

        {-(at(s, 0, i + 1) - at(s, 0, i)) * @day / (tai_day(s, i + 1) - tai_day(s, i)), :derived,
         status}
    end
  end
end
