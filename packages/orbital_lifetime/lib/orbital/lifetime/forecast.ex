defmodule Orbital.Lifetime.Forecast do
  @moduledoc """
  Monthly solar activity scenarios from the six-column MSFC Table 3 layout.
  Dates refer to the start of the named UTC month.
  """
  alias Orbital.Astro.ReferenceData.MsisWeather
  @months ~w(JAN FEB MAR APR MAY JUN JUL AUG SEP OCT NOV DEC)
  @path Path.expand("../../../priv/dec2026.txt", __DIR__)
  @external_resource @path
  @bytes File.read!(@path)
  @bands %{"low" => 2, "nominal" => 1, "high" => 0}

  def shipped, do: parse!(@bytes)

  @doc "Parse monthly prediction text, with or without the table heading."
  def parse!(bytes) do
    rows =
      bytes
      |> String.split(~r/\R/, trim: true)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))
      |> Enum.drop_while(&(not Regex.match?(~r/^\d{4}\./, &1)))
      |> Enum.map(&row/1)

    unless length(rows) >= 2 and
             Enum.all?(Enum.chunk_every(rows, 2, 1, :discard), fn [{a, _}, {b, _}] ->
               b == a + 1
             end),
           do: raise(ArgumentError, "expected consecutive forecast months")

    %{rows: rows, sha256: :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)}
  end

  defp row(line) do
    [stamp, month | values] = String.split(line)
    t = String.to_float(stamp)
    year = trunc(t)
    m = round((t - year) * 12)
    [a, b, c, d, e, f] = Enum.map(values, &String.to_float/1)

    unless m in 0..11 and Enum.at(@months, m) == month and a >= b and b >= c and c > 0 and d >= e and
             e >= f and f >= 0 and d <= 400,
           do: raise(ArgumentError, "invalid forecast row")

    {year * 12 + m, {{a, d}, {b, e}, {c, f}}}
  rescue
    _ -> raise ArgumentError, "invalid forecast row: #{line}"
  end

  defp seconds(k),
    do: Date.diff(Date.new!(div(k, 12), rem(k, 12) + 1, 1), ~D[2000-01-01]) * 86400 - 43200

  @doc "Prepare a low, nominal or high scenario through an absolute UTC epoch in seconds past J2000."
  def weather!(forecast, name, stop) do
    col = Map.fetch!(@bands, name)
    {last, _} = List.last(forecast.rows)
    extended = stop > seconds(last)

    extra =
      if extended do
        if length(forecast.rows) < 132, do: raise(ArgumentError, "extension requires 132 months")
        cycle = Enum.take(forecast.rows, -132) |> List.to_tuple()

        Stream.iterate(last + 1, &(&1 + 1))
        |> Enum.reduce_while([], fn k, acc ->
          {_, v} = elem(cycle, rem(k - last - 1, 132))
          next = [{k, v} | acc]
          if seconds(k) >= stop, do: {:halt, Enum.reverse(next)}, else: {:cont, next}
        end)
      else
        []
      end

    rows =
      for {k, values} <- forecast.rows ++ extra do
        {f, ap} = elem(values, col)
        [seconds(k), f, f, ap]
      end

    p = MsisWeather.profile!(rows)

    fields = %{
      file_sha256: forecast.sha256,
      source: "MSFC Table 3",
      scenario: name,
      last_prediction_s: seconds(last),
      synthetic_extension: extended
    }

    %{p | identity: Map.merge(p.identity, fields)}
  end
end
