# G4a: rewrite `OrbitalDynamics.<removed_fun>` mentions in markdown docs to the package API named by
# refactor/analysis/G4a_facade_removed.exs (only where every arity maps to the same Module.fun).
# Run from the repo root: elixir refactor/scripts/G4a/retarget_docs.exs
root = File.cwd!()
{map, _} = Code.eval_file(Path.join(root, "refactor/analysis/G4a_facade_removed.exs"))

targets =
  map
  |> Enum.group_by(fn {{name, _}, _} -> name end, fn {_, {m, f, _}} -> {m, f} end)
  |> Enum.flat_map(fn {name, targets} ->
    case Enum.uniq(targets) do
      [{m, f}] -> [{Atom.to_string(name), "#{inspect(m)}.#{f}"}]
      _ -> []
    end
  end)
  |> Enum.sort_by(fn {n, _} -> -String.length(n) end)

alt = targets |> Enum.map(fn {n, _} -> Regex.escape(n) end) |> Enum.join("|")
rx = Regex.compile!("(?<![\\w.])OrbitalDynamics\\.(#{alt})(?![\\w])")
lookup = Map.new(targets)

files =
  Path.wildcard(Path.join(root, "packages/*/README.md")) ++
    Path.wildcard(Path.join(root, "packages/*/docs/**/*.md")) ++
    Path.wildcard(Path.join(root, "README.md"))

n =
  for f <- files, reduce: 0 do
    acc ->
      s = File.read!(f)
      t = Regex.replace(rx, s, fn _, name -> Map.fetch!(lookup, name) end)

      if t != s do
        File.write!(f, t)
        acc + 1
      else
        acc
      end
  end

IO.puts("docs rewritten: #{n}")
