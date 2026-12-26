defmodule Orbital.OrbitData.Ephemeris do
  @moduledoc """
  A single object's ordered OEM segments. The original packed histories are
  indexed by split TAI coordinates. Evaluation returns PV in the segment frame.
  """
  alias Orbital.Ccsds
  alias Orbital.Ccsds.Oem.History
  alias Orbital.Foundation.{Epoch, StateVector, Vector3}
  alias Orbital.OrbitData.Covariance
  defstruct [:epoch, :segments, :object_id, :has_covariance]
  @frames ~w(EME2000 J2000 GCRF TEME ITRF)
  @local ~w(RTN RIC RSW RSW_INERTIAL RSW_ROTATING)

  def valid_binding?({:hermite, d}), do: d in 3..15//2
  def valid_binding?({:lagrange, d}), do: d in 1..15
  def valid_binding?({:linear, 1}), do: true
  def valid_binding?(_), do: false

  @doc "Compile decoded OEM histories, applying a default only to wholly absent interpolation metadata."
  def new(%Ccsds.Oem{header: header, segments: [first | _] = segments}, default \\ nil) do
    epoch = instant(header.creation_date, "UTC", %{"field" => "CREATION_DATE"})
    arcs = Enum.with_index(segments, &compile(&1, &2, first.metadata, default))

    {:ok,
     %__MODULE__{
       epoch: epoch,
       object_id: first.metadata["OBJECT_ID"],
       segments: List.to_tuple(arcs),
       has_covariance: Enum.any?(arcs, &(&1.covariances.count > 0))
     }}
  catch
    {:invalid_oem, detail} -> {:error, detail}
  end

  defp fail(where, reason), do: throw({:invalid_oem, Map.put(where, "reason", to_string(reason))})

  defp compile(%{metadata: m, states: states, covariances: covs}, i, first, default) do
    loc = %{"segment" => i}

    for k <- ~w(OBJECT_NAME OBJECT_ID CENTER_NAME TIME_SYSTEM),
        m[k] != first[k],
        do: fail(Map.put(loc, "field", k), :inconsistent_metadata)

    unless m["CENTER_NAME"] == "EARTH", do: fail(loc, :unsupported_center)

    unless m["REF_FRAME"] in @frames and is_nil(m["REF_FRAME_EPOCH"]),
      do: fail(loc, :unsupported_frame)

    {:ok, frame} = Ccsds.Frame.resolve(m["REF_FRAME"], "EARTH")
    scale = m["TIME_SYSTEM"]
    unless scale in ~w(UTC TAI TT GPS), do: fail(loc, :unsupported_time_system)
    {method, degree} = binding(m, default, loc)
    nodes = if method == :hermite, do: div(degree + 1, 2), else: degree + 1
    if states.count < nodes, do: fail(loc, :insufficient_samples)
    start = instant(m["USEABLE_START_TIME"] || m["START_TIME"], scale, loc)
    stop = instant(m["USEABLE_STOP_TIME"] || m["STOP_TIME"], scale, loc)
    times = index(states, loc)

    if Epoch.compare(start, at(times, 0)) == :lt or
         Epoch.compare(stop, at(times, states.count - 1)) == :gt,
       do: fail(loc, :unbracketed_coverage)

    %{
      start: start,
      stop: stop,
      frame: frame,
      label: m["REF_FRAME"],
      method: method,
      degree: degree,
      nodes: nodes,
      states: states,
      times: times,
      covariances: covs,
      cov_times: index(covs, loc)
    }
  end

  defp binding(m, default, loc) do
    pair =
      case {m["INTERPOLATION"], m["INTERPOLATION_DEGREE"]} do
        {nil, nil} -> default || fail(loc, :missing_interpolation)
        {nil, _} -> fail(loc, :partial_interpolation)
        {_, nil} -> fail(loc, :partial_interpolation)
        {"HERMITE", d} -> {:hermite, d}
        {"LAGRANGE", d} -> {:lagrange, d}
        {"LINEAR", d} -> {:linear, d}
        _ -> fail(loc, :unsupported_interpolation)
      end

    if valid_binding?(pair), do: pair, else: fail(loc, :invalid_interpolation_degree)
  end

  defp instant(label, scale, loc) do
    with {:ok, e} <- Ccsds.Epoch.instant(label, scale), {:ok, t} <- Epoch.convert(e, :tai) do
      t
    else
      _ -> fail(loc, :invalid_epoch)
    end
  end

  defp index(h, loc) do
    {:ok, scale} = Ccsds.Epoch.resolve_scale(h.scale)

    {data, _} =
      Enum.reduce(0..(h.count - 1)//1, {<<>>, nil}, fn i, {acc, last} ->
        t =
          case History.time(h, i) do
            {:ok, s, fs} ->
              case Epoch.convert(Epoch.new!(s, fs, scale), :tai) do
                {:ok, t} -> t
                _ -> fail(Map.put(loc, "sample", i), :invalid_epoch)
              end

            {:error, :unrepresentable_utc_leap_second} ->
              b = elem(h.batches, div(i, h.size))
              instant(Ccsds.Ndm.Batch.tag(b, rem(i, h.size)), h.scale, Map.put(loc, "sample", i))

            {:error, r} ->
              fail(Map.put(loc, "sample", i), r)
          end

        if last && Epoch.compare(last, t) != :lt,
          do: fail(Map.put(loc, "sample", i), :epoch_order)

        if h.kind == :covariances do
          {:ok, c} = History.fetch(h, i)
          where = Map.put(loc, "covariance", i)

          unless is_nil(c.cov_ref_frame) or c.cov_ref_frame in @frames or
                   c.cov_ref_frame in @local,
                 do: fail(where, :unsupported_covariance_frame)

          unless match?({:ok, _}, Covariance.from_packed(c)), do: fail(where, :invalid_covariance)
        end

        {<<acc::binary, t.seconds::signed-64, t.femtoseconds::64>>, t}
      end)

    data
  end

  defp at(data, i) do
    <<_::binary-size(^i * 16), s::signed-64, fs::64, _::binary>> = data
    %Epoch{seconds: s, femtoseconds: fs, scale: :tai}
  end

  @doc false
  def report(e) do
    for s <- Tuple.to_list(e.segments) do
      %{
        "start_tai" => Epoch.to_map(s.start),
        "stop_tai" => Epoch.to_map(s.stop),
        "frame" => s.label,
        "method" => to_string(s.method),
        "degree" => s.degree,
        "samples" => s.states.count,
        "covariances" => s.covariances.count
      }
    end
  end

  defp upper(_, _, lo, lo), do: lo

  defp upper(data, t, lo, hi) do
    mid = div(lo + hi, 2)

    if Epoch.compare(at(data, mid), t) == :gt,
      do: upper(data, t, lo, mid),
      else: upper(data, t, mid + 1, hi)
  end

  defp locate(arcs, t, lo, lo) do
    if lo > 0 and Epoch.compare(t, elem(arcs, lo - 1).stop) != :gt,
      do: {:ok, lo - 1},
      else: {:error, {:outside_coverage, t}}
  end

  defp locate(arcs, t, lo, hi) do
    mid = div(lo + hi, 2)

    if Epoch.compare(elem(arcs, mid).start, t) == :gt,
      do: locate(arcs, t, lo, mid),
      else: locate(arcs, t, mid + 1, hi)
  end

  @doc "Does the full ordered TAI interval lie in the union of usable spans?"
  def covers?(%{segments: arcs}, a, b) do
    with {:ok, i} <- locate(arcs, a, 0, tuple_size(arcs)),
         {:ok, j} <- locate(arcs, b, 0, tuple_size(arcs)) do
      Enum.all?(i..(j - 1)//1, fn k -> elem(arcs, k).stop == elem(arcs, k + 1).start end)
    else
      _ -> false
    end
  end

  defp segment(%{segments: arcs}, epoch, side \\ :right) do
    with {:ok, t} <- Epoch.convert(epoch, :tai),
         {:ok, i} <- locate(arcs, t, 0, tuple_size(arcs)) do
      left = side == :left and i > 0 and elem(arcs, i - 1).stop == t
      {:ok, elem(arcs, if(left, do: i - 1, else: i)), t}
    end
  end

  @doc """
  Sample without extrapolation. At a shared endpoint, `:left` selects the
  ending segment and `:right` (default) selects the starting segment.
  """
  def evaluate(e, epoch, side \\ :right) when side in [:left, :right] do
    with {:ok, s, t} <- segment(e, epoch, side) do
      i = upper(s.times, t, 0, s.states.count) - 1
      {p, v} = if at(s.times, i) == t, do: pv(s, i), else: interpolate(s, i, t)
      {:ok, StateVector.new!(p, v, epoch, s.frame)}
    end
  rescue
    ArithmeticError -> {:error, :nonfinite_interpolation}
  end

  defp pv(s, i) do
    {:ok, r} = History.fetch(s.states, i)
    {{elem(r, 1), elem(r, 2), elem(r, 3)}, {elem(r, 4), elem(r, 5), elem(r, 6)}}
  end

  # Cardinal Lagrange bases and their derivatives, evaluated by the product
  # rule without division by query offsets. Centre positions to reduce
  # cancellation in the Hermite derivative.
  defp interpolate(s, i, t) do
    start = min(max(i + 1 - div(s.nodes, 2), 0), s.states.count - s.nodes)
    rows = for j <- start..(start + s.nodes - 1), do: {at(s.times, j), pv(s, j)}
    {origin, _} = pv(s, i)

    Enum.reduce(rows, {origin, {0.0, 0.0, 0.0}}, fn {a, {p, v}}, {pos, vel} ->
      {l, dl, slope} =
        Enum.reduce(rows, {1.0, 0.0, 0.0}, fn
          {^a, _}, acc ->
            acc

          {b, _}, {l, dl, slope} ->
            inv = 1 / Epoch.diff(a, b)
            q = Epoch.diff(t, b) * inv
            {l * q, dl * q + l * inv, slope + inv}
        end)

      p = Vector3.subtract(p, origin)

      if s.method == :hermite do
        dt = Epoch.diff(t, a)
        r = 1 - 2 * dt * slope
        w = l * l
        dw = 2 * l * dl

        {pos |> add(p, r * w) |> add(v, dt * w),
         vel |> add(p, r * dw - 2 * slope * w) |> add(v, w + dt * dw)}
      else
        {add(pos, p, l), add(vel, v, l)}
      end
    end)
  end

  defp add(x, y, k), do: Vector3.add(x, Vector3.scale(y, k))

  @doc false
  def covariance(e, query, max_offset) do
    with {:ok, s, t} <- segment(e, query) do
      n = s.covariances.count

      if n == 0 do
        :absent
      else
        times = s.cov_times
        j = upper(times, t, 0, n)

        i =
          cond do
            j == 0 -> 0
            j == n -> n - 1
            Epoch.diff_exact(t, at(times, j - 1)) < Epoch.diff_exact(at(times, j), t) -> j - 1
            true -> j
          end

        epoch = at(times, i)
        offset = Epoch.diff(t, epoch)

        if max_offset && abs(offset) > max_offset do
          {:unavailable, :covariance_too_distant}
        else
          {:ok, c} = History.fetch(s.covariances, i)
          {:ok, data} = Covariance.from_packed(c)

          {:supplied,
           %{
             matrix: data.matrix,
             units: data.unit_contract,
             frame: c.cov_ref_frame || s.label,
             epoch: epoch,
             source_epoch: c.epoch,
             offset_s: offset,
             propagated: false,
             attached_to_mean_elements: false
           }}
        end
      end
    end
  end
end
