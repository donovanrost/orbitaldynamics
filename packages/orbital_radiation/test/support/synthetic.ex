defmodule Orbital.Radiation.Synthetic do
  @moduledoc false
  alias Orbital.Radiation.{Native, TrappedFlux}

  def prepare do
    # First-order translation of a tilted dipole away from the South Atlantic.
    {a, b, c} = {0.05, -0.16, 1.0}
    {x, y, z} = {-0.06, 0.05, 0.035}

    coefficients = %{
      {1, 0} => {c, 0},
      {1, 1} => {a, b},
      {2, 0} => {3 * (c * z - (a * x + b * y) / 2), 0},
      {2, 1} => {3 * (c * x + a * z), 3 * (c * y + b * z)},
      {2, 2} => {1.5 * (a * x - b * y), 1.5 * (a * y + b * x)}
    }

    rows =
      for n <- 1..6, m <- 0..n do
        {g, h} = Map.get(coefficients, {n, m}, {0, 0})
        "#{n + 1} #{m + 1} #{31000 * g} #{31000 * h}"
      end

    field = Enum.join(["synthetic" | rows], "\n")

    planes =
      for {e, peak} <- [{100, 5000}, {1000, 4000}, {2000, 3000}, {3000, 3500}] do
        strings =
          for {l, f} <- [
                {900, 0},
                {1000, peak - 3000},
                {1200, peak},
                {1500, peak + 500},
                {3000, 0}
              ] do
            increments =
              if f == 0, do: [], else: List.duplicate(1000, if(e >= 2000, do: 3, else: 12))

            [3 + length(increments), l * 10, f | increments]
          end

        data = List.flatten(strings)
        [length(data) + 2, e | data]
      end

    body = List.flatten(planes) ++ [0]

    map =
      [2, 4, 1964, 100, 10000, 10000, 1000, length(body) | body]
      |> Enum.chunk_every(12)
      |> Enum.map_join("\n", fn row ->
        " " <> Enum.map_join(row, &String.pad_leading(to_string(&1), 6))
      end)

    %TrappedFlux{
      resource: Native.prepare(map, field, 2, 1964),
      provenance: %{"model" => "synthetic"}
    }
  end
end
