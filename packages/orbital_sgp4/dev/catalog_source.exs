Code.require_file("../orbital_orbit_data/dev/tle_members.exs")

defmodule CatalogSource do
  def members(n) do
    # Reuse the verification shapes from the prepared-model benchmark with
    # a common epoch and unique keys, omitting aliases from this workload.
    pairs =
      File.stream!("../orbital_orbit_data/test/fixtures/tle/SGP4-VER.TLE")
      |> Enum.filter(&String.starts_with?(&1, ["1 ", "2 "]))
      |> Enum.chunk_every(2)
      |> List.to_tuple()

    shapes = List.to_tuple(for i <- [0, 0, 0, 0, 0, 0, 0, 1, 3, 24], do: elem(pairs, i))

    for start <- 0..(n - 1)//90000 do
      rows =
        for j <- 1..min(n - start, 90000) do
          [a, b] = elem(shapes, rem(j, 10))
          id = String.pad_leading(to_string(j), 5, "0")
          a = binary_part(a, 0, 18) <> "24001.50000000" <> binary_part(a, 32, 37)
          [TleMembers.line(a, id, "        "), "\n", TleMembers.line(b, id, "        "), "\n"]
        end

      {"part-#{start}", IO.iodata_to_binary(rows), %{format: :tle, namespace: "S#{start}"}}
    end
  end
end
