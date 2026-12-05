defmodule Mix.Tasks.Orbital.Layers do
  use Mix.Task

  @shortdoc "Checks that library modules respect the declared layering"

  @moduledoc """
  Checks the library's internal layering against `layers.exs`.

      mix orbital.layers
      mix orbital.layers --config path/to/layers.exs

  `layers.exs` lists layers from the bottom of the stack to the top. Each layer
  names the `lib/` path prefixes it owns; a source file belongs to the layer with
  its longest matching prefix. The check uses the compiler's file dependency
  graph (`mix xref graph`) and fails when:

    * a file depends on a file in a higher layer
    * a `lib/` source file belongs to no layer
    * a layer contains a dependency cycle between its top-level namespaces
      (`orbital_dynamics/<namespace>` or `orbital/<package>/<namespace>`); a layer can opt out
      with `namespace_cycles: false` (a documented, logged exception)

  Compile-time, export and runtime dependencies all count.
  """

  @impl Mix.Task
  def run(args) do
    {opts, _rest} = OptionParser.parse!(args, strict: [config: :string])
    config_path = Keyword.get(opts, :config, "layers.exs")
    {layers, _binding} = Code.eval_file(config_path)

    Mix.Task.run("compile", [])
    edges = dependency_edges()

    case violations(layers, edges) do
      [] ->
        Mix.shell().info(
          "Layering OK: #{length(layers)} layers, #{length(edges)} file dependencies"
        )

      problems ->
        Enum.each(problems, fn problem -> Mix.shell().error(problem) end)
        Mix.raise("Layering check failed with #{length(problems)} problem(s)")
    end
  end

  @doc false
  def violations(layers, edges) do
    prefixes = prefixes(layers)
    files = edges |> Enum.flat_map(fn {from, to} -> [from, to] end) |> Enum.uniq()

    unassigned =
      for file <- files, String.starts_with?(file, "lib/"), is_nil(rank(file, prefixes)) do
        "unassigned file: #{file} (add its path prefix to a layer in layers.exs)"
      end

    upward =
      Enum.flat_map(edges, fn {from, to} ->
        case {rank(from, prefixes), rank(to, prefixes)} do
          {from_rank, to_rank}
          when is_integer(from_rank) and is_integer(to_rank) and to_rank > from_rank ->
            [
              "upward dependency: #{from} (#{layer_name(layers, from_rank)}) -> " <>
                "#{to} (#{layer_name(layers, to_rank)})"
            ]

          _ranks ->
            []
        end
      end)

    cycles =
      for {{name, layer_opts}, index} <- Enum.with_index(layers),
          Keyword.get(layer_opts, :namespace_cycles, true),
          cycle <- namespace_cycles(edges, prefixes, index) do
        "namespace cycle in layer #{name}: #{Enum.join(cycle, " <-> ")}"
      end

    Enum.sort(unassigned) ++ Enum.sort(upward) ++ cycles
  end

  defp dependency_edges do
    path =
      Path.join(
        System.tmp_dir!(),
        "orbital_layers_#{System.unique_integer([:positive])}.dot"
      )

    shell = Mix.shell()

    try do
      Mix.shell(Mix.Shell.Quiet)
      Mix.Task.rerun("xref", ["graph", "--format", "dot", "--output", path])
      Mix.shell(shell)

      path
      |> File.read!()
      |> String.split("\n")
      |> Enum.flat_map(fn line ->
        case Regex.run(~r/^\s*"([^"]+)" -> "([^"]+)"/, line) do
          [_, from, to] -> [{from, to}]
          nil -> []
        end
      end)
      |> Enum.uniq()
    after
      Mix.shell(shell)
      File.rm(path)
    end
  end

  defp prefixes(layers) do
    layers
    |> Enum.with_index()
    |> Enum.flat_map(fn {{_name, opts}, index} ->
      Enum.map(Keyword.fetch!(opts, :paths), &{String.trim_trailing(&1, "/"), index})
    end)
    |> Enum.sort_by(fn {prefix, _index} -> -String.length(prefix) end)
  end

  defp rank("lib/" <> relative, prefixes) do
    Enum.find_value(prefixes, fn {prefix, index} ->
      if relative == prefix or relative == prefix <> ".ex" or
           String.starts_with?(relative, prefix <> "/"),
         do: index
    end)
  end

  defp rank(_path, _prefixes), do: nil

  defp layer_name(layers, index), do: layers |> Enum.at(index) |> elem(0)

  defp namespace_cycles(edges, prefixes, layer_index) do
    graph =
      for {from, to} <- edges,
          rank(from, prefixes) == layer_index,
          rank(to, prefixes) == layer_index,
          namespace(from) != namespace(to),
          reduce: %{} do
        acc ->
          Map.update(
            acc,
            namespace(from),
            MapSet.new([namespace(to)]),
            &MapSet.put(&1, namespace(to))
          )
      end

    graph
    |> strongly_connected_components()
    |> Enum.filter(&(length(&1) > 1))
    |> Enum.map(&Enum.sort/1)
    |> Enum.sort()
  end

  defp namespace(path) do
    path
    |> String.replace_prefix("lib/orbital_dynamics/", "")
    |> String.replace(~r{^lib/orbital/[^/]+/}, "")
    |> String.split("/")
    |> hd()
    |> String.replace_suffix(".ex", "")
  end

  # Tarjan's algorithm over a map of node => MapSet of successors.
  defp strongly_connected_components(graph) do
    nodes =
      graph |> Map.keys() |> Enum.concat(Enum.flat_map(graph, fn {_k, v} -> v end)) |> Enum.uniq()

    initial = %{
      index: 0,
      indices: %{},
      lowlinks: %{},
      stack: [],
      on_stack: MapSet.new(),
      components: []
    }

    nodes
    |> Enum.reduce(initial, fn node, state ->
      if Map.has_key?(state.indices, node), do: state, else: connect(node, graph, state)
    end)
    |> Map.fetch!(:components)
  end

  defp connect(node, graph, state) do
    state = %{
      state
      | indices: Map.put(state.indices, node, state.index),
        lowlinks: Map.put(state.lowlinks, node, state.index),
        index: state.index + 1,
        stack: [node | state.stack],
        on_stack: MapSet.put(state.on_stack, node)
    }

    state =
      graph
      |> Map.get(node, MapSet.new())
      |> Enum.reduce(state, fn successor, state ->
        cond do
          not Map.has_key?(state.indices, successor) ->
            state = connect(successor, graph, state)
            lowlink = min(state.lowlinks[node], state.lowlinks[successor])
            %{state | lowlinks: Map.put(state.lowlinks, node, lowlink)}

          MapSet.member?(state.on_stack, successor) ->
            lowlink = min(state.lowlinks[node], state.indices[successor])
            %{state | lowlinks: Map.put(state.lowlinks, node, lowlink)}

          true ->
            state
        end
      end)

    if state.lowlinks[node] == state.indices[node] do
      {component, rest} = pop_component(state.stack, node, [])

      %{
        state
        | stack: rest,
          on_stack: Enum.reduce(component, state.on_stack, &MapSet.delete(&2, &1)),
          components: [component | state.components]
      }
    else
      state
    end
  end

  defp pop_component([node | rest], node, acc), do: {[node | acc], rest}
  defp pop_component([other | rest], node, acc), do: pop_component(rest, node, [other | acc])
end
