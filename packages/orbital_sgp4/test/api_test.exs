defmodule Orbital.Sgp4.ApiTest do
  use ExUnit.Case, async: true
  alias Orbital.Sgp4
  alias Orbital.Sgp4.{Batch, Propagator}
  alias Orbital.OrbitData.Tle
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, Spacecraft}
  alias Orbital.Astro.EarthOrientation.Parameters
  @source Path.expand("../../orbital_orbit_data/test/fixtures/tle/SGP4-VER.TLE", __DIR__)
  setup_all do
    models =
      for {:ok, r} <-
            Tle.decode_many(File.read!(@source), checksum: :record, trailing: :keep)
            |> Enum.take(4) do
        {:ok, m} = Sgp4.init(r.elements)
        m
      end

    {:ok, models: models}
  end

  test "bounds, modes and Vallado error codes", %{models: [m | _]} do
    assert {:error, %{reason: :time_out_of_range}} = Sgp4.propagate(m, 2_000_001)
    assert {:error, %{code: 2}} = Sgp4.init(%{m.elements | mean_motion_rev_per_day: 0})
    assert {:error, %{code: 1}} = Sgp4.init(%{m.elements | eccentricity: 1})
    assert {:error, %{reason: {:invalid_option, :mode}}} = Sgp4.init(m.elements, mode: :other)

    assert {:error, %{reason: {:invalid_option, :gravity}}} =
             Sgp4.init(m.elements, gravity: :other)

    assert {:error, _} = Sgp4.init(%{m.elements | frame: Frame.gcrf()})
    assert {:error, _} = Sgp4.init(%{m.elements | bstar: nil})
    assert {:ok, s} = Sgp4.state_at(m, m.elements.epoch)
    assert {:ok, ^s} = Sgp4.state_at(m, Epoch.convert!(s.epoch, :tai))
  end

  test "microsecond OMM epoch agrees with the Python OMM initializer" do
    read = fn name -> File.read!(Path.join([__DIR__, "fixtures", name])) end
    {:ok, message} = Orbital.Ccsds.Omm.decode(read.("deep_space.kvn"))
    {:ok, elements} = Orbital.OrbitData.Sgp4Elements.from_omm(message)
    {:ok, model} = Sgp4.init(elements)

    for [minutes | reference] <- JSON.decode!(read.("omm.json")) do
      {:ok, {r, v}} = Sgp4.propagate(model, minutes)

      for {{actual, expected}, i} <-
            Enum.zip(Tuple.to_list(r) ++ Tuple.to_list(v), reference) |> Enum.with_index(),
          do: assert_in_delta(actual, expected, if(i < 3, do: 1.0e-7, else: 1.0e-11))
    end
  end

  test "a sub-surface epoch preserves valid samples before and after perigee" do
    {:ok, r} =
      Tle.decode_many(File.read!(@source), checksum: :record, trailing: :keep)
      |> Enum.find(fn {:ok, r} -> r.elements.catalog_number == 28872 end)

    {:ok, m} = Sgp4.init(%{r.elements | mean_anomaly_deg: 0.0})
    assert m.epoch_status == 6
    assert {:error, %{code: 6}} = Sgp4.propagate(m, 0)
    assert {:ok, _} = Sgp4.propagate(m, -30)
    assert {:ok, _} = Sgp4.propagate(m, 30)
    epochs = Enum.map([0, -1800, 1800], &Epoch.add(m.elements.epoch, &1))
    assert {:ok, %{status: <<6, 0, 0>>}} = Batch.propagate([m], epochs)
  end

  test "fractional sampling and nondefault model settings survive scenario construction", %{
    models: [m | _]
  } do
    opts = [duration_s: 0.1 * 3, output_step_s: 0.1, gravity: :wgs84, mode: :afspc]
    {:ok, s} = Sgp4.scenario("test", Spacecraft.new!("test", 100), m.elements, opts)
    assert s.metadata["sgp4"] == %{"gravity" => "wgs84", "mode" => "afspc"}
    assert JSON.decode!(JSON.encode!(s.metadata)) == s.metadata
    {:ok, gp} = Propagator.propagate(s, [])
    {:ok, twobody} = Orbital.Astro.Propagators.TwoBody.propagate(s, [])
    epochs = Enum.map(gp.states, & &1.epoch)
    assert length(Enum.uniq(epochs)) == 4
    assert length(epochs) == length(twobody.states)

    for {epoch, state} <- Enum.zip(epochs, twobody.states) do
      # The integrator accumulates step durations; the GP grid uses absolute offsets.
      assert_in_delta Epoch.to_seconds(epoch), Epoch.to_seconds(state.epoch), 4.0e-9
    end
  end

  test "scenario consistency and unsupported inputs", %{models: [m | _]} do
    craft = Spacecraft.new!("test", 100)
    {:ok, s} = Sgp4.scenario("test", craft, m.elements, duration_s: 61, output_step_s: 30)
    assert {:ok, trajectory} = Propagator.propagate(s, [])
    assert length(trajectory.states) == 4
    assert List.last(trajectory.states).epoch == Epoch.add(s.initial_state.epoch, 61)

    for {changed, reason} <- [
          {%{s | mean_elements: nil}, :missing_mean_elements},
          {%{s | initial_state: %{s.initial_state | position_km: {0, 0, 0}}},
           :inconsistent_initial_state},
          {%{s | central_body: CentralBody.new!(:moon, 4902)}, :unsupported_central_body},
          {%{s | maneuvers: [:burn]}, :unsupported_maneuvers}
        ] do
      assert {:error, %{reason: ^reason}} = Propagator.propagate(changed, [])
    end
  end

  test "absolute unsorted grids, repeated queries, empty dimensions and failure slots", %{
    models: models
  } do
    m = List.last(models)
    epoch = m.elements.epoch
    models = [m, hd(models)]

    epochs = [
      Epoch.add(epoch, 86400),
      Epoch.add(epoch, -600),
      epoch,
      epoch,
      Epoch.add(epoch, 12_000_000, -123_456_789_012_345),
      Epoch.add(epoch, -600, -1),
      Epoch.add(epoch, 2_500_000 * 60)
    ]

    {:ok, packed} = Batch.propagate(models, epochs)
    assert packed.shape == {2, 7, 6}

    for {model, i} <- Enum.with_index(models), {t, j} <- Enum.with_index(epochs) do
      k = i * length(epochs) + j
      bytes = binary_part(packed.states, 48 * k, 48)

      case Sgp4.state_at(model, t) do
        {:ok, s} ->
          assert :binary.at(packed.status, k) == 0
          values = for <<f::float-little-64 <- bytes>>, do: f
          assert values == Tuple.to_list(s.position_km) ++ Tuple.to_list(s.velocity_km_s)

        {:error, e} ->
          assert :binary.at(packed.status, k) == e.code
          assert bytes == :binary.copy(<<0x7FF8000000000000::little-64>>, 6)
      end
    end

    assert {:ok, %{shape: {0, 7, 6}, states: <<>>}} = Batch.propagate([], epochs)
    assert {:ok, %{shape: {2, 0, 6}, status: <<>>}} = Batch.propagate(models, [])

    assert Enum.all?(
             Task.async_stream(1..8, fn _ -> Batch.propagate(models, epochs) end),
             &(&1 == {:ok, {:ok, packed}})
           )
  end

  test "resonant grids are scalar-exact across time reversals and native work limits", %{
    models: models
  } do
    alias Orbital.Sgp4.Native.V2
    m = List.last(models)
    assert elem(m.diagnostics, 3) == 2
    epoch = m.elements.epoch
    limit = V2.sample_limit()
    assert_raise ArgumentError, fn -> V2.propagate(m.handle, 14_401.0) end
    assert V2.propagate_dirty(m.handle, 14_401.0) == Sgp4.propagate(m, 14_401)

    assert_raise ArgumentError, fn ->
      V2.batch([m.handle], :binary.copy(<<0::128>>, limit + 1), <<>>)
    end

    assert_raise ArgumentError, fn ->
      V2.batch(List.duplicate(m.handle, limit + 1), <<0::128>>, <<>>)
    end

    # Check both axes, with repeated, sorted, and alternating long-arc epochs.
    for {objects, offsets} <- [
          {[m], Enum.to_list(0..limit)},
          {List.duplicate(m, div(limit, 3) + 1), [720, 0, -720]},
          {[m, m], List.duplicate([-2_000_000, 2_000_000], 8) |> List.flatten()}
        ] do
      epochs = Enum.map(offsets, &Epoch.add(epoch, &1 * 60))
      {:ok, packed} = Batch.propagate(objects, epochs)

      {states, codes} =
        epochs
        |> Enum.map(fn sample_epoch ->
          offset = Epoch.diff(sample_epoch, epoch) / 60

          case Sgp4.propagate(m, offset) do
            {:ok, {r, v}} ->
              bytes =
                for n <- Tuple.to_list(r) ++ Tuple.to_list(v),
                    into: <<>>,
                    do: <<n::float-little-64>>

              {bytes, <<0>>}

            {:error, error} ->
              {:binary.copy(<<0x7FF8000000000000::little-64>>, 6), <<error.code>>}
          end
        end)
        |> Enum.unzip()

      assert packed.states == :binary.copy(IO.iodata_to_binary(states), length(objects))
      assert packed.status == :binary.copy(IO.iodata_to_binary(codes), length(objects))
    end
  end

  test "dense reversed GCRF grids agree with exact single-epoch rotations", %{models: [m | _]} do
    {:ok, p} = Parameters.new(Map.new(Parameters.fields(), &{&1, 0.0}))
    opts = [frame: Frame.gcrf(), policy: p]
    epochs = for i <- 60..0//-1, do: Epoch.add(m.elements.epoch, i * 250)
    {:ok, tile} = Batch.propagate([m], epochs, opts)

    for {t, i} <- Enum.with_index(epochs) do
      {:ok, %{states: exact, status: <<0>>}} = Batch.propagate([m], [t], opts)
      segment = binary_part(tile.states, 48 * i, 48)

      # Peak component differences on this grid were 1.82e-12 km and 1.34e-15 km/s.
      expected = for <<f::float-little-64 <- exact>>, do: f
      actual = for <<f::float-little-64 <- segment>>, do: f

      for {{a, b}, index} <- Enum.zip(expected, actual) |> Enum.with_index() do
        assert_in_delta a, b, if(index < 3, do: 1.0e-11, else: 1.0e-14)
      end
    end
  end

  test "prepared batch rotations agree with independent PyERFA states", %{models: models} do
    fixture = File.read!(Path.join(__DIR__, "fixtures/frames.json")) |> JSON.decode!()

    {:ok, p} =
      Parameters.new(
        Map.new(Parameters.fields(), fn k ->
          {k, Map.fetch!(fixture["eop"], Atom.to_string(k))}
        end)
      )

    for row <- fixture["rows"], frame <- [Frame.gcrf(), Frame.itrf()] do
      m = Enum.at(models, row["index"])
      t = Epoch.add(m.elements.epoch, row["minutes"] * 60)
      {:ok, %{states: bytes, status: <<0>>}} = Batch.propagate([m], [t], frame: frame, policy: p)
      values = for <<f::float-little-64 <- bytes>>, do: f
      ref = row[Atom.to_string(frame.name)]

      for {{a, b}, i} <- Enum.zip(values, ref) |> Enum.with_index(),
          do: assert_in_delta(a, b, if(i < 3, do: 2.0e-8, else: 2.0e-9))
    end
  end
end
