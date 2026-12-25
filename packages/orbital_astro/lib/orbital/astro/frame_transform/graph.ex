defmodule Orbital.Astro.FrameTransform.Graph do
  @moduledoc false
  alias Orbital.Astro.FrameTransform.{Context, Tree, Prepared}
  alias Orbital.Astro.Environment.LunarOrientation, as: Lunar
  alias Orbital.Astro.EarthOrientation.Model
  alias Orbital.Foundation.{Epoch, Frame, Vector3}

  @earth [
    Frame.gcrf(),
    Frame.earth_inertial_j2000(),
    Frame.itrf(),
    Frame.mod(),
    Frame.tod(),
    Frame.mod_fk5(),
    Frame.tod_fk5(),
    Frame.gtod_fk5(),
    Frame.teme()
  ]
  @frames @earth ++
            [
              Frame.moon_icrf(),
              Frame.moon_eme2000(),
              Frame.moon_pa(),
              Frame.moon_me(),
              Frame.iau_moon(),
              Frame.emb_icrf(),
              Frame.emb_eme2000(),
              Frame.sun_icrf(),
              Frame.ssb_icrf(),
              Frame.earth_moon_rotating(),
              Frame.earth_moon_rotating(:moon),
              Frame.earth_moon_rotating(:earth)
            ]
  @identity %Prepared{matrix: {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}}
  @bias %Prepared{matrix: Model.bias()}
  @me %Prepared{matrix: Lunar.pa_to_me()}
  def frames, do: @frames

  # Non-terrestrial axes are connected to the Earth tree at GCRF.
  def earth_frame(frame) when frame in @earth, do: frame
  def earth_frame(_), do: Frame.gcrf()

  def prepare(src, dst, _, _) when src not in @frames or dst not in @frames,
    do: {:error, {:unsupported_frame_transform, {src.name, dst.name}}}

  def prepare(f, f, _, _), do: {:ok, @identity}

  def prepare(src, dst, epoch, c) when src in @earth and dst in @earth,
    do: earth(src, dst, epoch, c)

  def prepare(%{orientation: :moon_pa}, %{orientation: :moon_me}, _, _), do: {:ok, @me}

  def prepare(%{orientation: :moon_me}, %{orientation: :moon_pa}, _, _),
    do: {:ok, Prepared.inverse(@me)}

  def prepare(src, dst, epoch, c) do
    with {:ok, tdb} <- Epoch.convert(epoch, :tdb, c.time_options),
         t = Epoch.to_seconds(tdb),
         {:ok, left} <- axes(src, epoch, t, c),
         {:ok, right} <- axes(dst, epoch, t, c),
         {:ok, offset} <- offset(src.center, dst.center, c, t) do
      back = if left == @identity, do: @identity, else: Prepared.inverse(left)
      translated = %{back | offset: offset}

      {:ok,
       cond do
         right == @identity -> translated
         translated == @identity -> right
         true -> Prepared.compose(right, translated)
       end}
    end
  rescue
    ArithmeticError -> {:error, :degenerate_frame}
  end

  defp offset(center, center, _, _), do: {:ok, nil}
  defp offset(a, b, c, t), do: Context.offset(c, a, b, t)

  defp earth(a, b, e, c) do
    if is_nil(c.earth) and
         (a.orientation in [:itrs, :teme_vallado, :gtod_iau1982_1994] or
            b.orientation in [:itrs, :teme_vallado, :gtod_iau1982_1994]),
       do: {:error, {:missing_frame_data, :earth_orientation}},
       else: Tree.prepare(a, b, e, c.earth || :model_only)
  end

  defp axes(%{orientation: o}, _, _, _) when o in [:icrf, :gcrs], do: {:ok, @identity}
  defp axes(%{orientation: :j2000}, _, _, _), do: {:ok, @bias}
  defp axes(f, e, _, c) when f in @earth, do: earth(Frame.gcrf(), f, e, c)
  defp axes(%{orientation: :iau_moon}, _, t, _), do: rotation(Lunar.iau(t))

  defp axes(%{orientation: o}, _, t, c) when o in [:moon_pa, :moon_me] do
    with {:ok, pa} <- rotation(Lunar.rotation(c.lunar, t)) do
      {:ok, if(o == :moon_pa, do: pa, else: Prepared.compose(@me, pa))}
    end
  end

  defp axes(%{orientation: :earth_moon_rotating}, _, t, c) do
    with {:ok, r, v, a} <- Context.relative_motion(c, t) do
      h = Vector3.cross(r, v)
      d = Vector3.norm(r)
      l = Vector3.norm(h)
      x = Vector3.scale(r, 1 / d)
      z = Vector3.scale(h, 1 / l)
      # The normal itself moves under out-of-plane acceleration.
      omega = {d * Vector3.dot(a, z) / l, 0, l / (d * d)}
      {:ok, %Prepared{matrix: {x, Vector3.cross(z, x), z}, omega: omega}}
    end
  end

  defp rotation({:ok, m, w}), do: {:ok, %Prepared{matrix: m, omega: w}}
  defp rotation(error), do: error
end
