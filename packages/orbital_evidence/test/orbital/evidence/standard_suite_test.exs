defmodule Orbital.Evidence.StandardSuiteTest do
  use ExUnit.Case, async: true
  alias Orbital.Evidence.Truth

  test "CARA member provenance agrees with upstream locks and the separate probability oracle" do
    suite = Truth.load!("standard_suite.cara")
    index = JSON.decode!(suite.members["member_sources.json"])
    locks = JSON.decode!(suite.members["sha256.json"])

    assert Enum.sort(Map.keys(index)) ==
             Enum.sort(Map.keys(suite.members) -- ["member_sources.json"])

    assert suite.descriptor.provenance["licence"]["spdx"] == "NASA-1.3"

    for file <- ~w(omitron.json duration.json offset_variation.json) do
      assert index[file]["licence"] =~ "NASA-1.3"
      digest = Orbital.Artifact.Encoding.sha256_hex(suite.members[file])
      assert Enum.any?(suite.descriptor.members, &(&1["name"] == file and &1["sha256"] == digest))
    end

    for {file, name} <- [
          {"omitron.json", "PcCircle_UnitTest.m"},
          {"duration.json", "LinearConjDuration_UnitTest.m"}
        ] do
      [{path, hash}] = Map.to_list(index[file]["inputs"])
      assert Path.basename(path) == name
      assert locks[path] == hash
      assert Orbital.Artifact.Dataset.Bundle.input_digest!(suite, path) == hash
    end

    assert index["offset_variation.json"]["inputs"] == "offset_variation.json#/sources"
    sources = JSON.decode!(suite.members["offset_variation.json"])["sources"]
    common = Map.take(locks, Map.keys(sources))
    assert map_size(common) == 86
    assert Map.take(sources, Map.keys(common)) == common
    truth = Truth.load!("truth.probability")

    assert Orbital.Artifact.Dataset.Bundle.input_digest!(truth, "omitron.json") ==
             Orbital.Artifact.Encoding.sha256_hex(suite.members["omitron.json"])
  end

  @tag :tmp_dir
  test "a changed standard suite member fails admission", %{tmp_dir: dir} do
    id = "standard_suite.erfa"
    File.cp_r!(Truth.path(id), dir)
    File.write!(Path.join(dir, "cases.json"), "changed")
    assert_raise ArgumentError, ~r/cases.json/, fn -> Truth.load!(id, dir) end
  end

  test "the index covers all retained collections and every member verifies" do
    root = Path.expand("../../../..", __DIR__)

    paths =
      for pattern <- [
            "orbital_*/priv/validation/**",
            "orbital_*/test/fixtures/**",
            "orbital_fixtures/standard_suites/**"
          ],
          p <- Path.wildcard(Path.join([root, pattern, "dataset.json"])),
          do: Path.relative_to(Path.dirname(p), root)

    assert Enum.sort(paths) == Enum.sort(for {_, {path, _}} <- Truth.index(), do: path)

    bundles = Map.new(Truth.index(), fn {id, _} -> {id, Truth.load!(id).descriptor} end)
    for {id, d} <- bundles, do: assert(d.kind == id)

    members =
      for {_, d} <- bundles, m <- d.members, into: MapSet.new(), do: {m["name"], m["sha256"]}

    for {id, d} <- bundles,
        %{"name" => name, "sha256" => hash} <- d.provenance["generator"]["inputs"] do
      cond do
        String.ends_with?(name, [".py", ".exs", ".java", ".sh"]) and
            not MapSet.member?(members, {name, hash}) ->
          {path, _} = Map.fetch!(Truth.index(), id)
          local = Path.join([root, hd(Path.split(path)), "dev", name])
          assert Orbital.Artifact.Encoding.sha256_hex(File.read!(local)) == hash, "#{id}: #{name}"

        name in ~w(case.properties dependencies.lock data.lock goce20.gfc SGP4-VER.TLE reference-output.json alfano.json cdms.json omitron.json) or
            (name == "finals2000A.all" and String.starts_with?(id, "truth.orekit.")) ->
          assert MapSet.member?(members, {name, hash}), "#{id}: #{name}"

        true ->
          :ok
      end
    end
  end
end
