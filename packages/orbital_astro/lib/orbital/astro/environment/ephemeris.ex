defmodule Orbital.Astro.Environment.Ephemeris do
  @moduledoc """
  Geometric target-minus-observer states from prepared Chebyshev records.
  Sources include caller-supplied type 2 or 3 SPK files and bounded analytic Sun and Moon fits.
  Load a path or `{:binary, bytes}`, then prepare an inclusive pair/window.
  Numeric queries use TDB seconds past J2000. Distances are km and speeds km/s.
  ICRF-aligned axes are independent of the choice of origin.
  """
  alias __MODULE__.{Chain, DAF, Segment}
  alias Orbital.Astro.Environment.EphemerisTime
  alias Orbital.Foundation.Epoch

  defstruct [:target, :observer, :lo, :hi, :axes, :outputs, :pieces, :identity, :provenance]

  @ids %{
    ssb: 0,
    mercury_barycenter: 1,
    venus_barycenter: 2,
    earth_moon_barycenter: 3,
    mars_barycenter: 4,
    jupiter_barycenter: 5,
    saturn_barycenter: 6,
    uranus_barycenter: 7,
    neptune_barycenter: 8,
    pluto_barycenter: 9,
    sun: 10,
    mercury: 199,
    venus: 299,
    moon: 301,
    earth: 399
  }

  def load(source, opts \\ []), do: DAF.load(source, opts)

  @doc false
  def describe_source(record, %__MODULE__{provenance: %{"kind" => "analytic"} = p}),
    do: Map.put(record, :provenance, p)

  def describe_source(record, _), do: record

  def body_name(id),
    do:
      Enum.find_value(@ids, Integer.to_string(id), fn {name, i} ->
        if i == id, do: Atom.to_string(name)
      end)

  def prepare(%DAF{} = kernel, target, observer, {start, stop}, opts \\ []) do
    axes = Keyword.get(opts, :axes, :icrf)
    outputs = Keyword.get(opts, :outputs, :state)
    conversion = Keyword.get(opts, :time_options, [])

    with {:ok, target} <- id(target),
         {:ok, observer} <- id(observer),
         {:ok, lo, hi} <- window({start, stop}, conversion) do
      if lo <= hi and axes in [:icrf, :eci_j2000] and outputs in [:position, :state] do
        DAF.with_records(kernel, fn read ->
          spans = Chain.pieces(kernel.segments, target, observer, lo, hi)

          pieces =
            Enum.map(spans, fn {a, b, left, right, path} ->
              chain =
                Enum.map(path, &Segment.prepare(&1, read, kernel.order, a, b, axes, outputs))

              {a, b, left, right, Segment.combine(chain)}
            end)

          segments =
            for {_, _, _, _, path} <- spans, {_, s} <- path, uniq: true do
              Map.new(s, fn {k, v} -> {Atom.to_string(k), v} end)
            end

          identity =
            {1, kernel.sha256, target, observer, lo, hi, axes, outputs, pieces}
            |> Orbital.Artifact.CanonicalTerm.digest!()

          provenance = %{
            "file_sha256" => kernel.sha256,
            "size_bytes" => kernel.size,
            "internal_file_name" => kernel.name,
            "dataset_label" => kernel.label,
            "segments" => segments,
            "prepared_sha256" => identity
          }

          provenance =
            Map.merge(provenance, EphemerisTime.evidence([start.scale, stop.scale], conversion))

          {:ok,
           %__MODULE__{
             target: target,
             observer: observer,
             lo: lo,
             hi: hi,
             axes: axes,
             outputs: outputs,
             pieces: pieces,
             identity: identity,
             provenance: provenance
           }}
        end)
      else
        {:error, :invalid_ephemeris_configuration}
      end
    end
  end

  @doc false
  def window({start, stop}, conversion) do
    with :ok <- window_options(conversion, start, stop),
         {:ok, a} <- Epoch.convert(start, :tdb, conversion),
         {:ok, b} <- Epoch.convert(stop, :tdb, conversion),
         do: {:ok, Epoch.to_seconds(a), Epoch.to_seconds(b)}
  end

  defp window_options(options, start, stop) do
    cond do
      not Keyword.keyword?(options) ->
        {:error, :invalid_conversion_options}

      start != stop and match?({:fairhead_bretagnon, _, _}, options[:tdb_model]) ->
        {:error, :observer_requires_single_epoch}

      true ->
        :ok
    end
  end

  defp id(value) when is_integer(value), do: {:ok, value}

  defp id(value) do
    case Map.fetch(@ids, value) do
      {:ok, _} = found -> found
      :error -> {:error, {:unknown_body, value}}
    end
  end

  @doc "Prepare the derivative of the velocity series for a rotating frame."
  def acceleration_grid(%__MODULE__{outputs: :state} = p) do
    for {lo, hi, l, r, chain} <- p.pieces do
      {lo, hi, l, r, Enum.map(chain, &Segment.acceleration/1)}
    end
  end

  def acceleration(grid, t), do: sum(Chain.select(grid, t), t, :position)

  @doc false
  def angles(p, t), do: query(p, t, :angles)

  def position(p, t), do: query(p, t, :position)
  def state(p, t), do: query(p, t, :state)

  def at(p, epoch, opts \\ []) do
    with {:ok, tdb} <- Epoch.convert(epoch, :tdb, opts),
         do: query(p, Epoch.to_seconds(tdb), p.outputs)
  end

  @doc "Evaluate an ordered batch of TDB seconds, retaining each input's success or error."
  def batch(%__MODULE__{outputs: output} = p, times)
      when output in [:position, :state] and is_list(times) do
    if Enum.count_until(times, 32) == 32 do
      case __MODULE__.Native.batch(p, times) do
        :scalar -> scalar_batch(p, times)
        results -> results
      end
    else
      scalar_batch(p, times)
    end
  end

  def batch(p, times), do: scalar_batch(p, times)

  defp scalar_batch(p, times),
    do:
      Enum.map(times, fn t ->
        case query(p, t, p.outputs) do
          {:error, _} = error -> error
          value -> {:ok, value}
        end
      end)

  defp query(%{outputs: :position}, _, :state), do: {:error, :velocity_not_prepared}

  defp query(%{lo: lo, hi: hi, pieces: pieces}, t, kind)
       when is_number(t) and t >= lo and t <= hi do
    chain = Chain.select(pieces, t)
    pos = sum(chain, t, if(kind == :angles, do: :angles, else: :position))
    if kind == :position, do: pos, else: {pos, sum(chain, t, :velocity)}
  end

  defp query(p, t, _), do: {:error, {:outside_ephemeris_coverage, p.target, p.observer, t}}

  defp sum(chain, t, kind) do
    Enum.reduce(chain, {0.0, 0.0, 0.0}, fn s, {a, b, c} ->
      {x, y, z} = Segment.evaluate(s, t, kind)
      {a + x, b + y, c + z}
    end)
  end
end
