defmodule Orbital.Astro.FrameTransform.Context do
  @moduledoc """
  Immutable sources for geometric transformations. Select centre pairs in
  either direction. Include {:moon, :earth} to enable synodic axes. Reuse the
  context over the prepared interval. No file is read during evaluation.
  """
  alias Orbital.Astro.Environment.{Ephemeris, CR3BP}
  alias Orbital.Astro.EarthOrientation.{Parameters, Timeline}
  alias Orbital.Foundation.{Epoch, Vector3}
  defstruct [:earth, :lunar, :acceleration, pairs: %{}, time_options: []]

  @doc "Prepare direct ICRF state handles from a loaded SPK or a circular system."
  def prepare(source, pairs, {a, b}, opts \\ []) do
    ctx = %__MODULE__{
      earth: opts[:earth],
      lunar: opts[:lunar],
      time_options: opts[:time_options] || []
    }

    Enum.reduce_while(pairs, {:ok, ctx}, fn pair, {:ok, c} ->
      {target, observer} = if pair == {:earth, :moon}, do: {:moon, :earth}, else: pair

      case handle(source, target, observer, {a, b}, ctx.time_options) do
        {:ok, h} ->
          c = %{c | pairs: Map.put(c.pairs, {target, observer}, h)}

          c =
            if {target, observer} == {:moon, :earth},
              do: %{c | acceleration: acceleration(h)},
              else: c

          {:cont, {:ok, c}}

        error ->
          {:halt, error}
      end
    end)
  end

  defp handle(%CR3BP{} = sys, t, o, {a, b}, opts)
       when t in [:earth, :moon, :earth_moon_barycenter] and
              o in [:earth, :moon, :earth_moon_barycenter] do
    with {:ok, x} <- Epoch.convert(a, :tdb, opts), {:ok, y} <- Epoch.convert(b, :tdb, opts) do
      {:ok, %{CR3BP.source(sys, t, o, :icrf) | lo: Epoch.to_seconds(x), hi: Epoch.to_seconds(y)}}
    end
  end

  defp handle(%CR3BP{}, _, _, _, _), do: {:error, :invalid_circular_pair}

  defp handle(kernel, t, o, span, opts),
    do: Ephemeris.prepare(kernel, t, o, span, time_options: opts)

  defp acceleration(%Ephemeris{} = h), do: Ephemeris.acceleration_grid(h)
  defp acceleration(%CR3BP.Source{} = h), do: h

  def describe(c) do
    %{
      ephemerides:
        Enum.map(c.pairs, fn {_, h} -> Map.take(h, [:target, :observer, :identity, :lo, :hi]) end),
      lunar: c.lunar && Map.take(c.lunar, [:sha256, :lo, :hi]),
      earth: earth_evidence(c.earth)
    }
  end

  defp earth_evidence(%Timeline{} = t), do: Timeline.describe(t)
  defp earth_evidence(%Parameters{} = p), do: Timeline.describe(p)
  defp earth_evidence({:iers, p, _}), do: earth_evidence(p)

  defp earth_evidence({:fk5, source, choice}),
    do: %{model: :iau_1976_1980_fk5, pole: choice, source: earth_evidence(source)}

  defp earth_evidence(policy), do: policy

  def offset(ctx, src, dst, t) do
    case {ctx.pairs[{src, dst}], ctx.pairs[{dst, src}]} do
      {nil, nil} ->
        {:error, {:missing_frame_data, :ephemeris}}

      {nil, h} ->
        with {:ok, {r, v}} <- state(h, t), do: {:ok, {Vector3.scale(r, -1), Vector3.scale(v, -1)}}

      {h, _} ->
        state(h, t)
    end
  end

  defp state(h, t) when t >= h.lo and t <= h.hi, do: {:ok, h.__struct__.state(h, t)}
  defp state(h, t), do: {:error, {:outside_ephemeris_coverage, h.target, h.observer, t}}

  def relative_motion(c, t) do
    with {:ok, {r, v}} <- offset(c, :moon, :earth, t) do
      a =
        case c.acceleration do
          %CR3BP.Source{} = h -> CR3BP.Source.acceleration(h, t)
          grid -> Ephemeris.acceleration(grid, t)
        end

      {:ok, r, v, a}
    end
  end
end
