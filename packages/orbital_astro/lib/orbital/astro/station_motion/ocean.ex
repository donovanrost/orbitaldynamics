defmodule Orbital.Astro.StationMotion.Ocean do
  @moduledoc false
  alias Orbital.Astro.StationMotion.{Admittance, BLQ}
  alias Orbital.Astro.Tides.Arguments
  @external_resource Path.expand("../../../../priv/earth_orientation/admint.txt", __DIR__)
  @tides Admittance.weights(@external_resource)
  alias Orbital.Astro.StationMotion.Native

  @packed for {k, offset, _} <- @tides,
              x <- Tuple.to_list(k) ++ [offset],
              into: <<>>,
              do: <<x::float-native>>

  def prepare(blq, backend \\ :elixir)

  def prepare(blq, :native) do
    for row <- prepare(blq), x <- Tuple.to_list(row), into: <<>>, do: <<x::float-native>>
  end

  def prepare(%BLQ{rows: [u, w, s, pu, pw, ps]}, :elixir) do
    input =
      Enum.zip_with([u, w, s, pu, pw, ps], fn [a, b, c, d, e, f] ->
        {x, y} = polar(a, d)
        {i, j} = polar(b, e)
        {m, n} = polar(c, f)
        {x, y, i, j, m, n}
      end)
      |> List.to_tuple()

    for {_, _, weights} <- @tides do
      Enum.reduce(weights, {0.0, 0.0, 0.0, 0.0, 0.0, 0.0}, fn {i, k}, {a, b, c, d, e, f} ->
        {u, v, w, x, y, z} = elem(input, i)
        {a + k * u, b + k * v, c + k * w, d + k * x, e + k * y, f + k * z}
      end)
    end
  end

  defp polar(a, p) do
    lag = p * :math.pi() / 180
    {a * :math.cos(lag), a * :math.sin(lag)}
  end

  def epoch(arguments, backend \\ :elixir)
  def epoch(%{doodson: angles, rates: rates}, :native), do: Native.phases(@packed, angles, rates)

  def epoch(%{doodson: angles, rates: rates}, :elixir) do
    for {k, offset, _} <- @tides do
      theta = Arguments.angle(k, angles) + offset
      omega = Arguments.angle(k, rates)
      c = :math.cos(theta)
      s = :math.sin(theta)
      {c, s, -s * omega, c * omega}
    end
  end

  def state(coeff, phases) when is_binary(coeff), do: Native.sum(coeff, phases)
  def state(coeff, phases), do: sum(coeff, phases, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
  defp sum([], [], u, w, s, du, dw, ds), do: {{u, w, s}, {du, dw, ds}}

  defp sum([{a, b, c, d, e, f} | cs], [{x, y, p, q} | ps], u, w, s, du, dw, ds) do
    sum(
      cs,
      ps,
      u + a * x + b * y,
      w + c * x + d * y,
      s + e * x + f * y,
      du + a * p + b * q,
      dw + c * p + d * q,
      ds + e * p + f * q
    )
  end
end
