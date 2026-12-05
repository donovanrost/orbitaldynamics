defmodule Orbital.Workspace.Fixture do
  @moduledoc false
  # Builds throwaway workspace trees for the tests.

  def write!(root, files) do
    for {path, content} <- files do
      full = Path.join(root, path)
      File.mkdir_p!(Path.dirname(full))
      File.write!(full, content)
    end

    root
  end

  def mix_exs(app, deps) do
    dep_lines =
      Enum.map_join(deps, ",\n", fn
        {name, opts} -> ~s(      {:#{name}, path: "../#{name}", #{opts}})
        name -> ~s(      {:#{name}, path: "../#{name}"})
      end)

    """
    defmodule #{Macro.camelize(Atom.to_string(app))}.MixProject do
      use Mix.Project

      def project do
        [app: :#{app}, version: "0.1.0", deps: deps()]
      end

      defp deps do
        [
    #{dep_lines}
        ]
      end
    end
    """
  end

  # `graph` is a keyword list of package => deps; every package gets a mix.exs.
  def packages!(root, graph, registry \\ nil) do
    files =
      for {name, deps} <- graph do
        {"packages/#{name}/mix.exs", mix_exs(name, deps)}
      end

    write!(root, files)

    if registry do
      write!(root, [{"packages.exs", inspect(registry, limit: :infinity, pretty: true) <> "\n"}])
    end

    root
  end
end
