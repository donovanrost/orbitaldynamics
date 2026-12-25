defmodule Orbital.Foundation.FairheadBretagnon do
  @moduledoc false
  # Adapted from ERFA v2.0.1 dtdb.c. See priv/erfa for attribution and licence.
  @external_resource Path.expand("../../../priv/erfa/fairhd.tsv", __DIR__)
  rows =
    for line <- File.stream!(@external_resource) do
      [a, b, c] = line |> String.split() |> Enum.map(&String.to_float/1)
      {a, b, c}
    end

  # Sum small terms first within each power as in ERFA. Generate bounded
  # expressions so the hot loop needs neither table reads nor tuple unpacking.
  {_, []} =
    Enum.reduce([474, 205, 85, 20, 3], {0, rows}, fn count, {power, rest} ->
      {terms, rest} = Enum.split(rest, count)
      name = :"w#{power}"

      body =
        terms
        |> Enum.reverse()
        |> Enum.chunk_every(32)
        |> Enum.with_index()
        |> Enum.reduce(0.0, fn {block, i}, sum ->
          part = :"#{name}_#{i}"

          expr =
            Enum.reduce(block, quote(do: acc), fn {a, b, c}, acc ->
              quote do: unquote(acc) + unquote(a) * :math.sin(unquote(b) * t + unquote(c))
            end)

          defp unquote(part)(unquote(quote(do: t)), unquote(quote(do: acc))), do: unquote(expr)
          quote do: unquote(part)(t, unquote(sum))
        end)

      defp unquote(name)(unquote(quote(do: t))), do: unquote(body)
      {power + 1, rest}
    end)

  def offset(seconds) do
    t = seconds / 31_557_600_000
    series(t) + masses(t)
  end

  def offset(seconds, {east, u, v}, ut) do
    t = seconds / 31_557_600_000
    site(t, 2 * :math.pi() * ut + east, u, v) + series(t) + masses(t)
  end

  defp series(t), do: t * (t * (t * (t * w4(t) + w3(t)) + w2(t)) + w1(t)) + w0(t)

  defp masses(t) do
    0.00065e-6 * :math.sin(6069.776754 * t + 4.021194) +
      0.00033e-6 * :math.sin(213.299095 * t + 5.543132) -
      0.00196e-6 * :math.sin(6208.294251 * t + 5.696701) -
      0.00173e-6 * :math.sin(74.781599 * t + 2.435900) + 0.03638e-6 * t * t
  end

  # Moyer/Murray observer correction with Simon et al. fundamental arguments.
  defp site(t, solar, u, v) do
    w = t / 3600
    sun = rad(280.46645683 + 1_296_027_711.03429 * w)
    anomaly = rad(357.52910918 + 1_295_965_810.481 * w)
    moon = rad(297.85019547 + 16_029_616_012.090 * w)
    jupiter = rad(34.35151874 + 109_306_899.89453 * w)
    saturn = rad(50.07744430 + 44_046_398.47038 * w)

    0.00029e-10 * u * :math.sin(solar + sun - saturn) +
      0.00100e-10 * u * :math.sin(solar - 2 * anomaly) +
      0.00133e-10 * u * :math.sin(solar - moon) +
      0.00133e-10 * u * :math.sin(solar + sun - jupiter) -
      0.00229e-10 * u * :math.sin(solar + 2 * sun + anomaly) -
      0.02200e-10 * v * :math.cos(sun + anomaly) +
      0.05312e-10 * u * :math.sin(solar - anomaly) -
      0.13677e-10 * u * :math.sin(solar + 2 * sun) -
      1.31840e-10 * v * :math.cos(sun) +
      3.17679e-10 * u * :math.sin(solar)
  end

  defp rad(deg), do: :math.fmod(deg, 360.0) * (:math.pi() / 180)
end
