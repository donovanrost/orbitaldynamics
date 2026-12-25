defmodule Orbital.Astro.FrameTransform.FK5 do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation.{FK5, Matrix, Model, Parameters}
  alias Orbital.Astro.FrameTransform.Prepared
  alias Orbital.Foundation.Epoch

  # A contiguous section of the FK5 chain is evaluated in forward order.
  # Both nutation and apparent sidereal time use the same corrected angles.
  def prepare([:polar], _, p, _), do: {:ok, polar(p)}

  def prepare(edges, epoch, p, choice) do
    opts = if p, do: Parameters.time_options(p), else: []

    with {:ok, tt} <- Epoch.convert(epoch, :tt, opts),
         {:ok, offsets} <- offsets(edges, choice, p),
         {:ok, ut} <- ut1(edges, epoch, opts) do
      t = Epoch.to_seconds(tt)
      angles = if offsets, do: corrected(t, offsets)

      result =
        Enum.reduce(edges, nil, fn edge, prev ->
          next =
            case edge do
              :precession -> precession(t)
              :nutation -> nutation(angles)
              :sidereal -> sidereal(t, angles, epoch, ut, p)
              :polar -> polar(p)
            end

          if prev, do: Prepared.compose(next, prev), else: next
        end)

      {:ok, %{result | tt: tt, ut1: ut}}
    end
  end

  defp offsets([:precession], _, _), do: {:ok, nil}
  defp offsets(_, :none, _), do: {:ok, {0.0, 0.0, 0.0, 0.0}}
  defp offsets(_, :published_iau1980, %{fk5: pair}) when not is_nil(pair), do: {:ok, pair}
  defp offsets(_, _, _), do: {:error, {:missing_frame_data, :fk5_pole_offsets}}

  defp ut1(edges, e, opts),
    do: if(:sidereal in edges, do: Epoch.convert(e, :ut1, opts), else: {:ok, nil})

  defp corrected(t, {dp, de, rp, re}) do
    {{p, u}, {e, v}} = FK5.nut80(t)
    {FK5.obl80(t), {p + dp, u + rp}, {e + de, v + re}}
  end

  defp precession(t) do
    {{a, u}, {b, v}, {c, w}} = FK5.precession(t)
    Prepared.compose(z(-c, -w), Prepared.compose(y(b, v), z(-a, -u)))
  end

  defp nutation({{a, u}, {b, v}, {c, w}}) do
    Prepared.compose(x(-a - c, -u - w), Prepared.compose(z(-b, -v), x(a, u)))
  end

  defp sidereal(t, {eps, psi, _}, epoch, ut, p) do
    {ee, rate} = FK5.equinox(t, psi, eps, FK5.complementary?(t))
    seconds = Epoch.to_seconds(ut)

    gmst =
      if epoch.scale == :utc,
        do: Model.gmst82(Epoch.to_seconds(epoch), p.supplied.ut1_utc_s),
        else: Model.gmst82(seconds)

    z(gmst + ee, Model.gmst82_rate(seconds) * (1 + p.ut1_rate) + rate)
  end

  defp polar(p) do
    {dx, dy, _, _} = p.pole_rates

    %Prepared{
      matrix: Model.polar(p.xp_rad, p.yp_rad, 0),
      omega: {-dy, -dx * :math.cos(p.yp_rad), -dx * :math.sin(p.yp_rad)}
    }
  end

  defp x(a, r), do: %Prepared{matrix: Matrix.rx(a), omega: {r, 0, 0}}
  defp y(a, r), do: %Prepared{matrix: Matrix.ry(a), omega: {0, r, 0}}
  defp z(a, r), do: %Prepared{matrix: Matrix.rz(a), omega: {0, 0, r}}
end
