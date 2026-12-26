defmodule Orbital.Estimation.Station.Ionosphere do
  @moduledoc false
  import Orbital.Estimation.Station.Differential
  alias Orbital.Estimation.Station.Atmosphere
  alias Orbital.Foundation.Epoch
  # e²/(8π² ε₀ mₑ), TECU to electrons/m², metres to kilometres.
  @k 40.3082e13

  def prepare(nil, _, _), do: {:ok, nil}
  def prepare({:stec, data}, t, opts), do: prepare_data(data, nil, t, opts)

  def prepare({:vtec, data, {:single_layer, h, r}}, t, opts)
      when is_number(h) and h > 0 and is_number(r) and r > 0,
      do: prepare_data(data, (r / (r + h)) ** 2, t, opts)

  def prepare(_, _, _), do: {:error, :invalid_ionosphere}

  defp prepare_data(data, k, t, opts) do
    with {:ok, utc} <- Epoch.convert(t, :utc, opts),
         {:ok, {tec, rate}} <- Atmosphere.sample(data, utc, opts) do
      {:ok, {tec, rate, k}}
    else
      {:error, :no_troposphere_coverage} -> {:error, :no_ionosphere_coverage}
      _ -> {:error, :invalid_ionosphere}
    end
  end

  def delay({tec, rate, k}, s, ds, f, df) do
    {factor, slope} = mapping(k, s, ds)
    scale = divide(@k, mul(f, f))
    delay = mul(mul(tec, factor), scale)

    drift =
      sub(mul(scale, add(mul(rate, factor), mul(tec, slope))), divide(mul(2, mul(delay, df)), f))

    {delay, drift}
  end

  defp mapping(nil, _, _), do: {1, 0}

  defp mapping(k, s, ds) do
    q = add(1 - k, mul(k, mul(s, s)))
    m = divide(1, sqrt(q))
    {m, divide(mul(-k, mul(m, mul(s, ds))), q)}
  end
end
