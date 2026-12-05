defmodule Orbital.Workspace.Rename do
  @moduledoc """
  Plans and applies a module-namespace rename across the workspace (`mix orbital.rename`).

  See `Orbital.Workspace.Rename.Engine` for the rewrite rules. This module finds the files,
  runs the engine on each in parallel, decides which files move to match their new module
  name, validates the whole plan and then applies it.

  ## File moves

  A file moves when it lives under a `lib/` or `test/` directory, defines a top-level module
  whose name is renamed, and its path below that directory is `Macro.underscore(old_module)`
  plus `.ex`/`.exs`. It moves to `Macro.underscore(new_module)` below the same directory, in
  the same package. Files whose path did not follow the module name are rewritten in place and
  listed as `kept`.
  """

  alias Orbital.Workspace.Rename.Engine

  @skip_dirs ~w(deps _build node_modules .git cover tmp .elixir_ls)
  @text_exts ~w(.md .heex .eex .leex)
  @elixir_exts ~w(.ex .exs)

  @type file_plan :: %{
          path: Path.t(),
          new_path: Path.t() | nil,
          output: binary(),
          changed?: boolean(),
          result: Engine.result(),
          kept: String.t() | nil
        }

  @doc "Evaluates map files into one list of `{old, new}` tuples."
  @spec load_maps([Path.t()]) :: [{String.t(), String.t()}]
  def load_maps([]), do: raise(Mix.Error, message: "give at least one --map FILE")

  def load_maps(files) do
    Enum.flat_map(files, fn file ->
      unless File.regular?(file), do: raise(Mix.Error, message: "map file #{file} does not exist")
      {value, _binding} = Code.eval_file(file)

      unless is_list(value),
        do:
          raise(Mix.Error,
            message: "#{file} must evaluate to a list of {\"Old\", \"New\"} tuples"
          )

      value
    end)
  end

  @doc """
  Plans the rename over the given directories (option `exclude:` lists files to skip, such as
  the map files themselves). Returns `%{files: [file_plan], errors: [String.t()]}`
  where only files that change or move are included.
  """
  @spec plan([Path.t()], [{String.t(), String.t()}], keyword()) :: %{
          files: [file_plan()],
          errors: [String.t()]
        }
  def plan(dirs, entries, opts \\ []) do
    map = Engine.build_map(entries)
    excluded = opts |> Keyword.get(:exclude, []) |> MapSet.new(&Path.expand/1)

    files =
      dirs
      |> Enum.flat_map(&list_files/1)
      |> Enum.reject(&MapSet.member?(excluded, Path.expand(&1)))
      |> Task.async_stream(&plan_file(&1, map),
        max_concurrency: System.schedulers_online(),
        ordered: true,
        timeout: :infinity
      )
      |> Enum.flat_map(fn {:ok, plan} -> List.wrap(plan) end)

    %{files: files, errors: validate_moves(files)}
  end

  defp list_files(dir) do
    if File.dir?(dir), do: walk(dir), else: []
  end

  defp walk(dir) do
    dir
    |> File.ls!()
    |> Enum.sort()
    |> Enum.flat_map(fn entry ->
      path = Path.join(dir, entry)

      cond do
        File.dir?(path) and entry in @skip_dirs ->
          []

        File.dir?(path) and String.starts_with?(path |> Path.dirname() |> Path.basename(), "priv") and
            entry == "static" ->
          []

        File.dir?(path) ->
          walk(path)

        File.regular?(path) ->
          [path]

        true ->
          []
      end
    end)
  end

  defp kind(path) do
    ext = Path.extname(path)

    cond do
      ext in @elixir_exts -> :elixir
      ext in @text_exts -> :text
      ext == ".json" -> :list_only
      true -> nil
    end
  end

  defp plan_file(path, map) do
    with kind when not is_nil(kind) <- kind(path),
         {:ok, source} <- File.read(path),
         true <- String.valid?(source) and Engine.relevant?(map, source) do
      result = Engine.rewrite(source, kind, map)
      {new_path, kept} = target_path(path, result)
      changed? = result.output != source

      if changed? or new_path != nil or result.strings != [] or result.warnings != [] or
           kept != nil do
        %{
          path: path,
          new_path: new_path,
          output: result.output,
          changed?: changed?,
          result: result,
          kept: kept
        }
      end
    else
      _skip -> nil
    end
  end

  defp target_path(path, %{primary: {old, new}}) when old != new do
    segments = Path.split(path)

    case Enum.find_index(segments, &(&1 in ["lib", "test"])) do
      nil ->
        {nil, "#{old}: not under lib/ or test/"}

      index ->
        {prefix, [dir | inside]} = Enum.split(segments, index)
        ext = Path.extname(path)
        relative = inside |> Path.join() |> String.replace_suffix(ext, "")

        if relative == Macro.underscore(old) do
          {Path.join(prefix ++ [dir, Macro.underscore(new) <> ext]), nil}
        else
          {nil, "#{old}: path does not follow the module name"}
        end
    end
  end

  defp target_path(_path, _result), do: {nil, nil}

  defp validate_moves(files) do
    moves = for %{path: from, new_path: to} <- files, to != nil, do: {from, to}
    sources = MapSet.new(moves, &elem(&1, 0))

    duplicates =
      moves
      |> Enum.group_by(&elem(&1, 1), &elem(&1, 0))
      |> Enum.filter(fn {_to, froms} -> length(froms) > 1 end)
      |> Enum.map(fn {to, froms} -> "#{Enum.join(froms, ", ")} would all move to #{to}" end)

    clashes =
      for {from, to} <- moves,
          File.exists?(to),
          not MapSet.member?(sources, to),
          do: "#{from} would move to #{to}, which exists"

    Enum.sort(duplicates ++ clashes)
  end

  @doc "Writes the planned changes: rewritten contents first, then the file moves."
  @spec apply_plan(%{files: [file_plan()]}) :: :ok
  def apply_plan(%{files: files}) do
    for %{path: path, output: output, changed?: true} <- files, do: File.write!(path, output)

    for %{path: from, new_path: to} when to != nil <- files do
      File.mkdir_p!(Path.dirname(to))
      File.rename!(from, to)
      remove_empty_dirs(Path.dirname(from))
    end

    :ok
  end

  defp remove_empty_dirs(dir) do
    with {:ok, []} <- File.ls(dir),
         :ok <- File.rmdir(dir) do
      remove_empty_dirs(Path.dirname(dir))
    else
      _stop -> :ok
    end
  end

  @doc "Counts for the summary."
  @spec counts(%{files: [file_plan()]}) :: map()
  def counts(%{files: files}) do
    %{
      files_changed: Enum.count(files, & &1.changed?),
      files_moved: Enum.count(files, &(&1.new_path != nil)),
      modules_renamed:
        files |> Enum.map(&Enum.count(&1.result.defs, fn {o, n} -> o != n end)) |> Enum.sum(),
      references: files |> Enum.map(& &1.result.refs) |> Enum.sum(),
      aliases: files |> Enum.map(& &1.result.aliases) |> Enum.sum(),
      strings_listed: files |> Enum.map(&length(&1.result.strings)) |> Enum.sum(),
      warnings: files |> Enum.map(&length(&1.result.warnings)) |> Enum.sum(),
      kept: Enum.count(files, &(&1.kept != nil))
    }
  end
end
