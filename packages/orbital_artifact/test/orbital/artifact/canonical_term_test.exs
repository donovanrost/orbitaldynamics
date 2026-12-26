defmodule Orbital.Artifact.CanonicalTermTest do
  use ExUnit.Case, async: true

  alias Orbital.Artifact.CanonicalTerm

  test "independent compact JSON profile vectors" do
    for row <- File.read!("dev/canonical_json.json") |> :json.decode() do
      value =
        case row do
          %{"value" => value} ->
            value

          %{"binary64" => bits} ->
            Enum.map(bits, fn hex ->
              <<x::float>> = Base.decode16!(hex, case: :lower)
              x
            end)
        end

      assert IO.iodata_to_binary(Orbital.Artifact.Encoding.canonical_json(value)) ==
               row["wire"]

      assert Orbital.Artifact.Encoding.content_digest(value) == row["sha256"]
    end
  end

  test "Python wire and digest vectors" do
    for row <- File.read!("dev/canonical_term.json") |> JSON.decode!() do
      term = decode(row["input"])

      assert CanonicalTerm.encode(term) ==
               {:ok, Base.decode16!(row["encoding_hex"], case: :lower)}

      assert CanonicalTerm.stream_digest!(term) == row["sha256"]
      assert CanonicalTerm.prefix!(term, 8) == binary_part(row["sha256"], 0, 8)
      assert CanonicalTerm.digest(term) == {:ok, row["sha256"]}
    end
  end

  test "calendar vectors describe actual standard library structs" do
    vectors =
      for row <- File.read!("dev/canonical_term.json") |> JSON.decode!(), into: %{} do
        {decode(row["input"]), Base.decode16!(row["encoding_hex"], case: :lower)}
      end

    date = ~D[2024-02-29]

    for time <- [~T[12:34:56], ~T[12:34:56.000], ~T[12:34:56.123456]] do
      utc = DateTime.new!(date, time, "Etc/UTC")
      paris = %{utc | time_zone: "Europe/Paris", zone_abbr: "CET", utc_offset: 3600}

      for term <- [date, time, NaiveDateTime.new!(date, time), utc, paris] do
        assert CanonicalTerm.encode(term) == {:ok, Map.fetch!(vectors, term)}
      end
    end
  end

  test "map representation, insertion order and scheduling are immaterial" do
    for size <- [12, 100] do
      pairs = for i <- 1..size, do: {{i, :a}, [i, %{time: ~T[12:34:56.000]}]}
      expected = CanonicalTerm.digest(Map.new(pairs))

      for result <-
            Task.async_stream(1..32, fn _ ->
              CanonicalTerm.digest(Map.new(Enum.shuffle(pairs)))
            end) do
        assert result == {:ok, expected}
      end
    end
  end

  test "unsupported values have a located reason" do
    for {kind, value} <- [
          pid: self(),
          reference: make_ref(),
          function: &self/0,
          bitstring: <<1::1>>,
          improper_list: [1 | 2]
        ] do
      assert {:error, {:unsupported_term, [:opts, 0, 1], ^kind}} =
               CanonicalTerm.digest(%{opts: [x: value]})
    end

    assert {:error, {:unsupported_term, [:map_key], :reference}} =
             CanonicalTerm.encode(%{make_ref() => 1})
  end

  defp decode(%{"map" => pairs}), do: Map.new(pairs, fn [k, v] -> {decode(k), decode(v)} end)
  defp decode(%{"atom" => a}), do: String.to_atom(a)
  defp decode(%{"integer" => n}), do: String.to_integer(n)

  defp decode(%{"float" => hex}) do
    <<f::float>> = Base.decode16!(hex, case: :lower)
    f
  end

  defp decode(%{"tuple" => list}), do: List.to_tuple(decode(list))
  defp decode(%{"bytes" => hex}), do: Base.decode16!(hex, case: :lower)
  defp decode(list) when is_list(list), do: Enum.map(list, &decode/1)
  defp decode(value), do: value
end
