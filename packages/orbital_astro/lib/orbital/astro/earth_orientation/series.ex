defmodule Orbital.Astro.EarthOrientation.Series do
  @moduledoc """
  An immutable finals2000A snapshot. Query times are bracketed in elapsed TAI
  seconds, including the extra SI second on a positive UTC leap day.
  """
  alias Orbital.Astro.EarthOrientation.{Finals2000A, Parameters}
  alias Orbital.Astro.InputIntegrity
  alias Orbital.Foundation.{Epoch, LeapSeconds}
  @day 86_400
  @enforce_keys [:first_mjd, :last_mjd, :columns, :provenance]
  defstruct @enforce_keys

  def from_file(path, identity, opts \\ []) do
    with {:ok, %{bytes: bytes}} <-
           InputIntegrity.verify_file(path, identity, consumer: "earth_orientation"),
         do: parse(bytes, opts)
  end

  def parse(bytes, opts \\ []) when is_binary(bytes) and is_list(opts) do
    set = Keyword.get(opts, :column_set, :bulletin_a)
    retrieved = Keyword.get(opts, :retrieved_on)

    with true <-
           set in [:bulletin_a, :bulletin_b] and (is_nil(retrieved) or is_struct(retrieved, Date)),
         {:ok, rows} <- Finals2000A.parse(bytes, set) do
      {first, _} = hd(rows)
      {last, _} = List.last(rows)
      columns = for i <- 0..9, do: List.to_tuple(Enum.map(rows, fn {_, row} -> elem(row, i) end))

      groups =
        for {name, i} <- [ut1: 6, polar_motion: 7, celestial_pole: 8], into: %{} do
          runs =
            rows
            |> Enum.chunk_by(fn {_, r} -> elem(r, i) end)
            |> Enum.map(fn group ->
              {start, r} = hd(group)
              {stop, _} = List.last(group)
              %{status: elem(r, i), first_mjd: start, last_mjd: stop}
            end)

          {name, runs}
        end

      provenance = %{
        format: :finals2000a,
        column_set: set,
        sha256: Base.encode16(:crypto.hash(:sha256, bytes), case: :lower),
        retrieved_on: retrieved,
        coverage_mjd: [first, last],
        groups: groups,
        leap_table: LeapSeconds.provenance(),
        beyond_leap_table_expiry: LeapSeconds.beyond_table?(utc_day(last)),
        interpolation: :centered_lagrange_or_linear
      }

      {:ok,
       %__MODULE__{
         first_mjd: first,
         last_mjd: last,
         columns: List.to_tuple(columns),
         provenance: provenance
       }}
    else
      false -> {:error, :invalid_series_options}
      error -> error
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

  @doc "Resolve an epoch on the continuous TAI axis. UT1 uses the interpolated UT1−TAI."
  def to_tai(%__MODULE__{} = s, %Epoch{scale: :ut1, seconds_since_j2000: ut}) do
    last = s.last_mjd - s.first_mjd
    first_t = tai_day(s, 0)
    last_t = tai_day(s, last)

    if ut < first_t + at(s, 0, 0) or ut > last_t + at(s, 0, last) do
      outside(s)
    else
      seed = min(max(ut - at(s, 0, 0), first_t), last_t)

      t =
        Enum.reduce(1..3, seed, fn _, t ->
          {a, b} = bracket(s, t)
          {offset, _, _} = interpolate(s, 0, 6, a, b, weights(s, a, b, t))
          min(max(ut - offset, first_t), last_t)
        end)

      {:ok, Epoch.new!(t, :tai)}
    end
  end

  def to_tai(%__MODULE__{}, epoch), do: Epoch.convert(epoch, :tai)

  def sample(s, epoch, policy \\ :allow)

  def sample(%__MODULE__{} = s, %Epoch{} = epoch, policy) when policy in [:allow, :reject] do
    with {:ok, tai} <- to_tai(s, epoch),
         {:ok, utc} <- Epoch.convert(tai, :utc),
         t = tai.seconds_since_j2000,
         true <- t >= tai_day(s, 0) and t <= tai_day(s, s.last_mjd - s.first_mjd) do
      {a, b} = bracket(s, t)
      w = weights(s, a, b, t)
      {ut, us, um} = interpolate(s, 0, 6, a, b, w)
      {xp, ps, pm} = interpolate(s, 1, 7, a, b, w)
      {yp, _, _} = interpolate(s, 2, 7, a, b, w)
      {dx, cs, cm} = interpolate(s, 3, 8, a, b, w)
      {dy, _, _} = interpolate(s, 4, 8, a, b, w)
      {lod, ls} = lod(s, a, b, t)
      statuses = %{ut1: us, polar_motion: ps, celestial_pole: cs, lod: ls}
      quality = statuses |> Map.values() |> Enum.uniq()

      if policy == :reject and quality != [:observed] do
        {:error, {:observed_eop_required, statuses}}
      else
        with {:ok, params} <-
               Parameters.new(%{
                 ut1_utc_s: ut + LeapSeconds.tai_minus_utc(utc.seconds_since_j2000),
                 xp_arcsec: xp,
                 yp_arcsec: yp,
                 dx_mas: dx,
                 dy_mas: dy,
                 lod_s: lod
               }) do
          {:ok, params,
           %{
             dataset_id: s.provenance.sha256,
             status: statuses,
             quality: if(length(quality) == 1, do: hd(quality), else: :mixed),
             bracket_mjd: {s.first_mjd + a, s.first_mjd + b},
             stencil: %{ut1: um, polar_motion: pm, celestial_pole: cm}
           }}
        end
      end
    else
      false -> outside(s)
      error -> error
    end
  end

  def sample(_, _, _), do: {:error, :invalid_eop_query}

  defp utc_day(day), do: (day - 51544.5) * @day
  defp at(s, column, i), do: elem(elem(s.columns, column), i)
  defp tai_day(s, i), do: utc_day(s.first_mjd + i) + at(s, 9, i)

  defp outside(s),
    do: {:error, {:outside_coverage, :earth_orientation, {s.first_mjd, s.last_mjd}}}

  defp bracket(s, t) do
    last = s.last_mjd - s.first_mjd
    i = min(last, floor((t - utc_day(s.first_mjd)) / @day))
    a = if t < tai_day(s, i), do: i - 1, else: i
    if t == tai_day(s, a), do: {a, a}, else: {a, a + 1}
  end

  defp weights(_, a, a, _), do: :node

  defp weights(s, a, b, t) do
    left = tai_day(s, a)
    right = tai_day(s, b)
    f = (t - left) / (right - left)

    if a == 0 or b == s.last_mjd - s.first_mjd do
      {f, nil}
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

      {f, cubic}
    end
  end

  defp interpolate(s, k, g, a, a, _), do: {at(s, k, a), at(s, g, a), :node}

  defp interpolate(s, k, g, a, b, {f, cubic}) do
    sa = at(s, g, a)
    sb = at(s, g, b)

    status =
      cond do
        sa == sb -> sa
        :absent in [sa, sb] -> :absent
        true -> :mixed
      end

    if cubic != nil and sa == sb and sa != :absent and at(s, g, a - 1) == sa and
         at(s, g, b + 1) == sa do
      {w0, w1, w2, w3} = cubic

      {w0 * at(s, k, a - 1) + w1 * at(s, k, a) + w2 * at(s, k, b) + w3 * at(s, k, b + 1), status,
       :cubic}
    else
      {at(s, k, a) + f * (at(s, k, b) - at(s, k, a)), status, :linear}
    end
  end

  defp lod(s, a, b, t) do
    case {at(s, 5, a), at(s, 5, b)} do
      {x, _} when a == b and is_number(x) ->
        {x, at(s, 6, a)}

      {x, y} when is_number(x) and is_number(y) ->
        {x + (y - x) * (t - tai_day(s, a)) / (tai_day(s, b) - tai_day(s, a)),
         if(at(s, 6, a) == at(s, 6, b), do: at(s, 6, a), else: :mixed)}

      _ ->
        i = min(a, s.last_mjd - s.first_mjd - 1)
        {-(at(s, 0, i + 1) - at(s, 0, i)) * @day / (tai_day(s, i + 1) - tai_day(s, i)), :derived}
    end
  end
end
