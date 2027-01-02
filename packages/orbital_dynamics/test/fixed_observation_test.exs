defmodule FixedObservationTest do
  use ExUnit.Case, async: false
  alias Orbital.Bench.ObservationPlan
  alias Orbital.Resources.{ShadowFrame, ShadowStudy}
  @root Path.expand("../../..", __DIR__)
  @example Path.join(@root, "examples/fixed_observation_consumer")
  @fixtures Path.join(@root, "packages/orbital_bench/native/observation/fixtures")

  @tag :integration
  @tag :tmp_dir
  @tag timeout: 180_000
  test "independent continuous scoring survives reversed placement and explicit retry", %{
    tmp_dir: dir
  } do
    File.cp_r!(Path.join(@example, "src"), Path.join(dir, "src"))

    files =
      for line <- File.stream!(Path.join(dir, "src/SHA256SUMS")) do
        [digest, name] = String.split(line)
        file = Path.join(dir, name)
        unless String.starts_with?(name, "src/"), do: File.cp!(Path.join(@fixtures, name), file)
        assert FixedObservation.hash(file) == digest
        {file, digest}
      end

    manifest = File.read!(Path.join(@example, "Cargo.toml.in"))

    deps =
      for name <-
            ~w(attitude_control attitude_simulation foundation_rotation foundation_estimate_tag estimation_navigation resources_shadow_observation resources_projection) do
        package = "orbital_" <> name
        path = Path.join([@root, "crates", package])
        "#{package} = { path = #{inspect(path)} }\n"
      end

    File.write!(Path.join(dir, "Cargo.toml"), [manifest, deps])
    {_, 0} = System.cmd("cargo", ~w(build --release --offline --target-dir target), cd: dir)
    binary = Path.join(dir, "target/release/fixed_observation_consumer")
    identity = [{binary, FixedObservation.hash(binary)} | files]
    # Only the coordinator reads the bench plan generator. Bind the resulting
    # ground inputs to every job before distribution.
    Code.require_file(Path.join(@root, "packages/orbital_bench/dev/support/observation_plan.ex"))
    plan = Map.new([300, 360], fn k -> {k, apply(ObservationPlan, :row, [k])} end)
    tape = File.read!(Path.join(dir, "input.bin"))

    assert binary_part(tape, 593, 2064) ==
             ShadowFrame.encode(plan[300]) <> ShadowFrame.encode(plan[360])

    cases =
      for {kind, names} <- [
            {"--emit", ~w(sim outage exact lapse expired stale faults partial)},
            {"--emit-recorded", ~w(nominal exact lapse expired stale fix)}
          ],
          name <- names do
        %{name: {kind, name}, binary: binary, identity: identity, plan: plan}
      end

    results =
      OrbitalDynamics.ReplayWorkers.check(
        FixedObservation,
        cases,
        [:orbital_resources, :orbital_activity],
        [ShadowFrame, ShadowStudy, FixedAdvisory]
      )

    assert length(results) == length(cases)
    scores = Enum.flat_map(results, & &1.scores)
    assert length(scores) == 28
    assert Enum.count(scores, fn {a, _, _, _} -> a == "execute" end) == 8
    assert Enum.count(scores, fn {a, b, _, _} -> a != b end) == 6
    IO.inspect(Enum.map(results, &{&1.name, &1.scores, &1.gaps}), limit: :infinity)

    read = fn file ->
      Path.join(dir, "src/" <> file)
      |> File.stream!()
      |> Stream.drop(1)
      |> Enum.map(&String.split/1)
    end

    expected = Map.new(read.("expected.txt"), fn [id | events] -> {id, events} end)

    jobs =
      for [id, physical, b, r, h] <- read.("cases.txt") do
        %{
          name: {"--audit", id},
          physical: physical,
          input: {id, b, r, h},
          events: Map.fetch!(expected, id),
          binary: binary,
          identity: identity,
          plan: plan
        }
      end

    assert length(jobs) == map_size(expected)
    assert length(Enum.uniq_by(jobs, & &1.name)) == length(jobs)

    {us, results} =
      :timer.tc(fn ->
        OrbitalDynamics.ReplayWorkers.check(
          FixedObservation,
          jobs,
          [:orbital_resources, :orbital_activity],
          [ShadowFrame, ShadowStudy, FixedAdvisory]
        )
      end)

    {[control], supported} = Enum.split_with(results, &(&1.name == {"--audit", "false"}))
    assert control.releases == 1
    assert hd(supported).releases == 1 and Enum.at(supported, 1).releases == 1
    scores = Enum.flat_map(supported, & &1.scores)

    IO.inspect(
      {us, length(supported), Enum.sum(Enum.map(supported, & &1.releases)),
       Enum.frequencies_by(scores, fn {a, b, _, _} -> {a, b} end)},
      label: "combined us, histories, releases and raw comparisons"
    )
  end
end
