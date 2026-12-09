defmodule Orbital.Sgp4.VerificationTest do
  use ExUnit.Case, async: true
  alias Orbital.OrbitData.Tle
  alias Orbital.Sgp4

  @fixtures Path.expand("../../orbital_orbit_data/test/fixtures/tle", __DIR__)
  setup_all do
    records =
      File.read!(Path.join(@fixtures, "SGP4-VER.TLE"))
      |> Tle.decode_many(checksum: :record, trailing: :keep)

    assert length(records) == 33
    {:ok, elements: Enum.map(records, fn {:ok, r} -> r.elements end)}
  end

  test "published TEME output and the seven first failing offsets", %{elements: elements} do
    bytes = File.read!(Path.join(@fixtures, "tcppver.out"))

    assert Base.encode16(:crypto.hash(:sha256, bytes), case: :lower) ==
             "687bf28dbe52df86e8e60ab5cb4a08d1aa3dbcaf4e63b1f7ab95f044fbe3833b"

    blocks = Regex.split(~r/^\s*\d+ xx\s*$/m, bytes, trim: true)
    assert length(blocks) == 33

    failures = %{
      22312 => {494.2028672, 1},
      28350 => {1560, 1},
      28872 => {55, 6},
      29141 => {440, 6},
      33333 => {25, 4}
    }

    for {{e, rows}, i} <- Enum.zip(elements, blocks) |> Enum.with_index() do
      if e.catalog_number == 33334 do
        {:ok, model} = Sgp4.init(e)
        assert model.epoch_status == 3
        assert {:error, %{code: 3}} = Sgp4.propagate(model, 0)
      else
        {:ok, m} = Sgp4.init(e)

        for row <- String.split(rows, "\n", trim: true) do
          [t | expected] =
            row
            |> String.split()
            |> Enum.take(7)
            |> Enum.map(&Float.parse/1)
            |> Enum.map(&elem(&1, 0))

          {:ok, {r, v}} = Sgp4.propagate(m, t)
          check(r, v, expected, if(i == 32, do: 2.0e-7, else: 1.0e-8), 1.0e-9, {i, t})
        end

        if failure = if(i == 32, do: {1_844_345, 6}, else: failures[e.catalog_number]) do
          {t, code} = failure
          assert {:error, %{code: ^code}} = Sgp4.propagate(m, t)
        end
      end
    end
  end

  test "double precision parity across gravity constants and operational modes", %{
    elements: elements
  } do
    Code.ensure_loaded!(Sgp4)

    cases =
      File.read!(
        System.get_env("SGP4_PARITY_FIXTURE", Path.join(__DIR__, "fixtures/parity.json"))
      )
      |> JSON.decode!()

    deltas =
      for c <- cases, reduce: [] do
        acc ->
          i = c["index"]

          model =
            Sgp4.init(Enum.at(elements, i),
              gravity: String.to_existing_atom(c["gravity"]),
              mode: String.to_existing_atom(c["mode"])
            )

          if match?({:ok, _}, model) do
            {:ok, m} = model
            assert m.epoch_days == c["epoch_days"]
            {motion, gsto, method, resonance, simplified} = m.diagnostics

            if c["no_unkozai"] do
              assert_in_delta motion, c["no_unkozai"], 1.0e-15
              assert {resonance, simplified} == {c["irez"], c["isimp"]}
            end

            assert_in_delta gsto, c["gsto"], 4.0e-12
            assert method == if(c["method"] == "d", do: :deep_space, else: :near_earth)
          end

          Enum.reduce(c["rows"], acc, fn [t, code | expected], stats ->
            result = with {:ok, m} <- model, do: Sgp4.propagate(m, t)

            if code == 0 do
              assert {:ok, {r, v}} = result

              diff =
                check(
                  r,
                  v,
                  expected,
                  if(i == 32, do: 2.0e-7, else: 1.0e-9),
                  1.0e-11,
                  {i, t, c["gravity"], c["mode"]}
                )

              [diff | stats]
            else
              assert {:error, %{code: ^code}} = result
              stats
            end
          end)
      end

    if System.get_env("SGP4_PARITY_FIXTURE") do
      {dr, dv} =
        Enum.flat_map(deltas, &Enum.take(&1, 3))
        |> Enum.max()
        |> then(&{&1, Enum.flat_map(deltas, fn d -> Enum.drop(d, 3) end) |> Enum.max()})

      all = List.flatten(deltas)

      IO.inspect(
        %{
          max_km: dr,
          max_km_s: dv,
          exact_components: Enum.count(all, &(&1 == 0)),
          components: length(all)
        },
        label: "SGP4 parity"
      )
    end
  end

  defp check(r, v, expected, r_tol, v_tol, label) do
    for {{a, b}, i} <-
          Enum.zip(Tuple.to_list(r) ++ Tuple.to_list(v), expected) |> Enum.with_index() do
      tol = if i < 3, do: r_tol, else: v_tol
      assert_in_delta a, b, tol, inspect({label, i, a - b, tol})
      abs(a - b)
    end
  end
end
