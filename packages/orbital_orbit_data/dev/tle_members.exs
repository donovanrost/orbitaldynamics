defmodule TleMembers do
  def line(raw, id, designator) do
    <<prefix::binary-size(2), _::binary-size(5), rest::binary-size(61), _::binary>> = raw
    body = prefix <> id <> rest

    body =
      if prefix == "1 ",
        do: binary_part(body, 0, 9) <> designator <> binary_part(body, 17, 51),
        else: body

    sum =
      for <<c <- body>>, reduce: 0 do
        n when c in ?0..?9 -> n + c - ?0
        n when c == ?- -> n + 1
        n -> n
      end

    body <> Integer.to_string(rem(sum, 10))
  end

  def members(n, offset \\ 0) do
    pairs =
      Path.join(__DIR__, "../test/fixtures/tle/SGP4-VER.TLE")
      |> File.stream!()
      |> Enum.filter(&String.starts_with?(&1, ["1 ", "2 "]))
      |> Enum.chunk_every(2)
      |> List.to_tuple()

    for shard <- 0..div(n - 1, 90000) do
      rows =
        for j <- 0..(min(n - 90000 * shard, 90000) - 1) do
          i = offset + j + 90000 * shard
          id = Integer.to_string(j + 1) |> String.pad_leading(5, "0")

          piece =
            <<?A + div(i, 676_000), ?A + rem(div(i, 26000), 26), ?A + rem(div(i, 1000), 26)>>

          des = "24" <> String.pad_leading(Integer.to_string(rem(i, 1000)), 3, "0") <> piece
          [a, b] = elem(pairs, rem(i, tuple_size(pairs)))
          [line(a, id, des), "\n", line(b, id, des), "\n"]
        end

      {"part-#{shard}", IO.iodata_to_binary(rows), %{format: :tle, namespace: "SHARD_#{shard}"}}
    end
  end
end
