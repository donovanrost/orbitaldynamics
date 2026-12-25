defmodule Orbital.Evidence.StandardSuiteTest do
  use ExUnit.Case, async: true
  alias Orbital.Evidence.Truth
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
