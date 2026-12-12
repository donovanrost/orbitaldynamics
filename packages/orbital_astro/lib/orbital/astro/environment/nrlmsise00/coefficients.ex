defmodule Orbital.Astro.Environment.NRLMSISE00.Coefficients do
  @moduledoc false
  # NRL GTD7BK, February 2002. Both backends compile this table.
  @external_resource Path.expand("../../../../../priv/nrlmsise00/coefficients.txt", __DIR__)
  for line <- File.stream!(@external_resource) do
    [name | values] = String.split(line)
    data = Enum.map(values, &String.to_float/1) |> List.to_tuple()
    def unquote(String.to_atom(name))(), do: unquote(Macro.escape(data))
  end
end
