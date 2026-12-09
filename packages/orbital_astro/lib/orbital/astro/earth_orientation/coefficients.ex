defmodule Orbital.Astro.EarthOrientation.Coefficients do
  @moduledoc false
  for name <- [:xls, :xpl, :s0, :s1, :s2, :s3, :s4] do
    path = Path.expand("../../../../priv/earth_orientation/#{name}.txt", __DIR__)
    @external_resource path
    rows =
      for line <- File.stream!(path) do
        line
        |> String.split()
        |> Enum.map(fn token ->
          case Integer.parse(token) do
            {int, ""} -> int
            _ -> String.to_float(token)
          end
        end)
        |> List.to_tuple()
      end

    def unquote(name)(), do: unquote(Macro.escape(Enum.reverse(rows)))
  end
end
