defmodule Orbital.MissionReference.TrajectoryBatchTest do
  use ExUnit.Case, async: false
  alias Orbital.Astro.Propagators.J2.Batch
  alias Orbital.MissionReference.{ConstellationScaling, ReferenceMission, TrajectoryBlocks}
  alias Orbital.MissionReference.TrajectoryBlocks.Preparation
  alias Orbital.Foundation.CentralBody

  @moduletag :integration

  setup_all do
    unless Batch.available?() do
      dir = Path.expand("../orbital_astro/native/j2_batch")
      {_, 0} = System.cmd(Path.join(dir, "build"), [], stderr_to_stdout: true)
      :ok = Batch.load(Path.join(dir, "target/release/liborbital_j2_batch"))
    end

    :ok
  end

  test "both fleet designs match the scalar stream and every checkpoint restart byte for byte" do
    for design <- ["illumination", "mixed"] do
      {fleet, _} = ConstellationScaling.fleet_inputs!(design, 6000, 1)

      indices = [
        0,
        1,
        2,
        3,
        599,
        999,
        1499,
        1500,
        1999,
        2500,
        2999,
        3000,
        3999,
        4499,
        5000,
        5500,
        5999
      ]

      assets = Enum.map(indices, &Enum.at(fleet["assets"], &1))

      m =
        fleet
        |> Map.delete("constellation")
        |> Map.merge(%{
          "assets" => assets,
          "duration_s" => 86400,
          "sample_step_s" => 30,
          "max_step_s" => 1
        })

      check(m)

      check(%{
        m
        | "assets" => Enum.take(assets, 2),
          "epoch_s" => m["epoch_s"] + 0.25,
          "duration_s" => 407.75,
          "sample_step_s" => 3,
          "max_step_s" => 2
      })
    end
  end

  defp check(m) do
    TrajectoryBlocks.with_store(fn dir ->
      reference = ReferenceMission.prepare_anchors!(m, dir, false, 1, nil, :reference)
      native = ReferenceMission.prepare_anchors!(m, dir, true, 2, nil, :native)
      dense = ReferenceMission.prepare_anchors!(m, dir, false, 2, nil, :native)
      assert reference.assets === native.assets
      assert reference.assets === dense.assets

      for {id, table} <- native.anchor_tables do
        assert {_, _, true} = table.replay
        expected = File.read!(reference.anchor_tables[id].path)
        assert File.read!(dense.anchor_tables[id].path) == expected
        assert byte_size(expected) == 56 * table.size
        assert File.stat!(table.path).size == 56 * div(table.size + 63, 64)
        assert TrajectoryBlocks.rows(table) == expected
        assert TrajectoryBlocks.rows(TrajectoryBlocks.portable(table)) == expected
      end
    end)
  end

  test "the actual dense size selects the representation and the scalar control stays scalar" do
    {m, _} = ConstellationScaling.fleet_inputs!("illumination", 2, 1)
    m = %{m | "duration_s" => 385, "sample_step_s" => 3, "max_step_s" => 1}
    bytes = 2 * 130 * 56

    TrajectoryBlocks.with_store(fn dir ->
      dense = ReferenceMission.prepare_anchors!(m, dir, :bounded, 2, %{spool_bytes: bytes})
      assert dense.spool_bytes == bytes

      seeds =
        ReferenceMission.prepare_anchors!(
          m,
          dir,
          :bounded,
          2,
          %{spool_bytes: bytes - 1},
          :reference
        )

      assert seeds.spool_bytes == 2 * 3 * 56

      for {id, table} <- seeds.anchor_tables do
        assert {_, _, false} = table.replay
        assert dense.anchor_tables[id].replay == nil
        assert TrajectoryBlocks.rows(table) == TrajectoryBlocks.rows(dense.anchor_tables[id])
      end
    end)
  end

  test "slot projection hands off one member and replay recovers identical rows from seeds" do
    {m, _} = ConstellationScaling.fleet_inputs!("mixed", 6, 1)
    m = %{m | "duration_s" => 407, "sample_step_s" => 3, "max_step_s" => 1}

    TrajectoryBlocks.with_store(fn dir, supervisor ->
      registry = :ets.new(:prepared_spacecraft, [:set, :protected])
      pipeline = {:pipeline, dir, registry, supervisor}
      p = ReferenceMission.prepare_anchors!(m, pipeline, true, 4, %{spool_bytes: 6 * 3 * 56})
      assert p.spool_bytes.() == 0
      assert File.ls!(dir) == []

      Enum.reduce(p.assets, nil, fn source, prev ->
        Orbital.MissionAnalysis.Asset.Source.prepare!(source)
        table = p.anchor_tables[source.id].()
        assert {:packed, _, bytes} = table.path
        assert byte_size(bytes) == 137 * 56
        assert :binary.referenced_byte_size(bytes) == byte_size(bytes)

        if prev do
          {id, previous} = prev
          replay = p.anchor_tables[id].()
          assert is_binary(replay.path)
          assert TrajectoryBlocks.rows(replay) == previous
        end

        {source.id, bytes}
      end)

      assert p.spool_bytes.() == 6 * 3 * 56
      assert length(File.ls!(dir)) == 6
    end)
  end

  test "malformed and over-limit batches are rejected before publication" do
    seed = <<0.0::float-native, 7000.0::float-native, 0::size(320)>>
    run = fn data -> Batch.run(data, CentralBody.earth(), 86400, 1, 1) end

    for invalid <- [
          <<>>,
          <<1>>,
          <<0::448>>,
          <<0x7FF0000000000000::native-64, 1.0::float-native, 0::320>>
        ] do
      assert {:error, :invalid_input} = run.(invalid)
    end

    assert {:error, :batch_limit} = run.(seed <> seed)

    assert {:error, :batch_limit} =
             Batch.run(:binary.copy(seed, 17), CentralBody.earth(), 86400, 30, 1)

    assert {:error, :invalid_input} = Batch.run(seed, CentralBody.earth(), 86401, 30, 1)
    assert {:error, :invalid_input} = Batch.run(seed, CentralBody.earth(), 86400, 30, 0)
  end

  test "bad chunks return control to scalar preparation in order and cancellation stops lookahead" do
    mesh = Preparation.new("dir", :native, CentralBody.earth(), 60, 30, 1)

    jobs =
      for i <- 1..10 do
        state = %{
          epoch: %{seconds_since_j2000: 1.0},
          position_km: {if(i == 3, do: 0.0, else: 7000.0), 0.0, 0.0},
          velocity_km_s: {0.0, 7.5, 0.0}
        }

        %{id: i, provider: :j2, scenario: %{id: i, initial_state: state}}
      end

    {pid, dir} =
      TrajectoryBlocks.with_store(fn dir, sup ->
        pid = Preparation.start(sup, jobs, mesh)
        assert byte_size(Preparation.take(pid, 1)) == 168
        for i <- 2..5, do: assert(is_nil(Preparation.take(pid, i)))
        assert byte_size(Preparation.take(pid, 6)) == 168
        assert File.ls!(dir) == []
        {pid, dir}
      end)

    refute Process.alive?(pid)
    refute File.exists?(dir)
  end
end
