defmodule Orbital.FixturesTest do
  use ExUnit.Case, async: true

  @packages Path.expand("..", Orbital.Fixtures.root())

  test "path/1 resolves inside the package" do
    assert File.dir?(Orbital.Fixtures.path("study_results"))
    assert File.regular?(Orbital.Fixtures.path("studies/leo_access_demo.json"))
  end

  test "every package link to a fixture directory resolves to this package" do
    links =
      for package <- File.ls!(@packages),
          dir <- Orbital.Fixtures.directories(),
          path = Path.join([@packages, package, dir]),
          package != "orbital_fixtures",
          match?({:ok, _}, File.read_link(path)),
          do: {path, dir}

    refute links == []

    for {path, dir} <- links do
      assert Path.expand(path) |> File.read_link!() |> Path.expand(Path.dirname(path)) ==
               Orbital.Fixtures.path(dir)
    end
  end

  test "no package keeps its own copy of a fixture directory" do
    copies =
      for package <- File.ls!(@packages),
          package != "orbital_fixtures",
          dir <- Orbital.Fixtures.directories(),
          path = Path.join([@packages, package, dir]),
          File.dir?(path),
          not match?({:ok, _}, File.read_link(path)),
          do: path

    assert copies == []
  end
end
