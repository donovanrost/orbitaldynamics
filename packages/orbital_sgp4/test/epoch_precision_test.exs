defmodule Orbital.Sgp4.EpochPrecisionTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.Epoch
  alias Orbital.OrbitData.{Sgp4Elements, Tle}
  alias Orbital.Sgp4
  alias Orbital.Sgp4.{Batch, Native.V2}

  @fs 1_000_000_000_000_000
  @source Path.expand("../../orbital_orbit_data/test/fixtures/tle/SGP4-VER.TLE", __DIR__)

  # Compare the exact binary rational returned by initialization with the split
  # coordinate in integer femtoseconds. Round only the final error to picoseconds.
  defp error_ps(elements) do
    {:ok, model} = Sgp4.init(elements)
    {n, d} = Float.ratio(model.epoch_days)
    e = elements.epoch
    exact = (18_263 * 86_400 + 43_200 + e.seconds) * @fs + e.femtoseconds
    div(abs(n * 86_400 * @fs - d * exact) + 500 * d, 1000 * d)
  end

  test "initialization loses precision even for exact decimal source epochs" do
    source = File.read!(@source)
    records = Tle.decode_many(source, checksum: :record, trailing: :keep)

    fractions =
      for <<"1 ", _::binary-size(22), digits::binary-size(8), _::binary>> <-
            String.split(source, "\n"),
          do: String.to_integer(digits)

    assert length(fractions) == 33

    errors =
      Enum.zip_with(records, fractions, fn {:ok, r}, digits ->
        e = r.elements.epoch
        since_midnight = Integer.mod(e.seconds + 43_200, 86_400) * @fs + e.femtoseconds
        assert since_midnight == digits * 864_000_000_000
        error_ps(r.elements)
      end)

    assert Enum.max(errors) == 19_783_630
    {:ok, message} = Orbital.Ccsds.Omm.decode(File.read!("test/fixtures/deep_space.kvn"))
    {:ok, elements} = Sgp4Elements.from_omm(message)
    assert elements.epoch.femtoseconds == 123_456_000_000_000
    assert error_ps(elements) == 6_080_956
  end

  test "split queries borrow across a second in both directions before projection" do
    [{:ok, r} | _] = Tle.decode_many(File.read!(@source), checksum: :record, trailing: :keep)
    before = Epoch.new!(820_929_599, @fs - 500_000, :utc)
    after_tick = Epoch.new!(820_929_600, 500_000, :utc)
    assert Epoch.to_seconds(before) == Epoch.to_seconds(after_tick)

    for {start, stop, ns} <- [{before, after_tick, 1}, {after_tick, before, -1}] do
      {:ok, model} = Sgp4.init(%{r.elements | epoch: start})
      {:ok, {p, v} = state} = Sgp4.propagate(model, ns * 1.0e-9 / 60)
      refute Sgp4.propagate(model, 0) == {:ok, state}

      expected =
        for x <- Tuple.to_list(p) ++ Tuple.to_list(v), into: <<>>, do: <<x::float-little>>

      assert {:ok, %{states: ^expected, status: <<0>>}} = Batch.propagate([model], [stop])

      for fs <- [-1, @fs] do
        assert_raise ArgumentError, fn ->
          V2.batch([model.handle], <<820_929_600::native-64, fs::native-signed-64>>, <<>>)
        end
      end
    end
  end
end
