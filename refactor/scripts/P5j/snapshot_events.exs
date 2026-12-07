# P5j: fuzz-snapshot the built pressure events of the *_pressure_events modules.
# usage (from packages/orbital_replanning_evidence): P5J_SNAP=path P5J_MODE=snap|check mix run ../../refactor/scripts/P5j/snapshot_events.exs
# Rows are random mixes of the keys and string literals each module's source mentions, so every
# branch of the event builders is exercised; old and new results must be equal term for term.
dir = "lib/orbital/replanning_evidence"
files = Path.wildcard(dir <> "/*pressure_events.ex")

funs = [
  {:pressure_event, 2},
  {:pressure_events, 2},
  {:pressure_events, 3},
  {:pressure_branch, 3},
  {:pressure_branch, 4},
  {:events, 2},
  {:review_row, 2},
  {:pressure_row, 2},
  {:source, 1}
]

:rand.seed(:exsss, {11, 22, 33})

results =
  for file <- Enum.sort(files), into: %{} do
    src = File.read!(file)
    [_, modname] = Regex.run(~r/defmodule ([\w.]+) do/, src)
    mod = Module.concat([modname])
    Code.ensure_loaded!(mod)
    keys = Regex.scan(~r/\["([a-z_0-9]+)"\]/, src) |> Enum.map(&Enum.at(&1, 1)) |> Enum.uniq()
    keys = keys ++ (Regex.scan(~r/"([a-z_0-9]+)" =>/, src) |> Enum.map(&Enum.at(&1, 1)))

    extra_src =
      Path.wildcard(dir <> "/**/*source_reports*.ex") |> Enum.map_join("\n", &File.read!/1)

    keys = keys ++ (Regex.scan(~r/"([a-z_0-9]+)"/, extra_src) |> Enum.map(&Enum.at(&1, 1)))
    keys = Enum.uniq(keys)

    lits =
      Regex.scan(~r/"([A-Za-z_0-9 \-]{1,40})"/, src) |> Enum.map(&Enum.at(&1, 1)) |> Enum.uniq()

    cmp =
      (Regex.scan(~r/\["([a-z_0-9]+)"\]\s*(?:==|!=)\s*"([^"]+)"/, src) ++
         Regex.scan(~r/"([a-z_0-9]+)" => "([^"]+)"/, src) ++
         Regex.scan(~r/\["([a-z_0-9]+)"\] (?:not )?in \[([^\]]*)\]/, src))
      |> Enum.flat_map(fn [_, k, v] ->
        for [_, lit] <-
              Regex.scan(~r/"([^"]+)"/, if(String.contains?(v, ~s(")), do: v, else: ~s("#{v}"))),
            do: {k, lit}
      end)
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    lits = lits ++ ["id_1", "id_2"]
    nums = [0, 1, 2, 3, 0.5, -1, 1.5]

    sub = fn ->
      for k <- Enum.take_random(keys, 5), into: %{}, do: {k, Enum.random(lits ++ nums)}
    end

    pool = fn ->
      case :rand.uniform(12) do
        1 -> nil
        2 -> ""
        3 -> true
        4 -> false
        5 -> []
        6 -> sub.()
        7 -> Enum.take_random(lits, 2)
        n when n in 8..9 -> Enum.random(nums)
        _ -> Enum.random(lits)
      end
    end

    rows =
      if System.get_env("P5J_MODE") == "check" do
        :erlang.binary_to_term(File.read!(System.fetch_env!("P5J_SNAP") <> ".rows"))[modname]
      else
        for _ <- 1..600 do
          density = Enum.random([0.3, 0.6, 0.9])
          base = for k <- keys, :rand.uniform() < density, into: %{}, do: {k, pool.()}
          boost = :rand.uniform() < 0.7

          base = if is_map(base["evidence"]), do: base, else: Map.delete(base, "evidence")

          Enum.reduce(cmp, base, fn {k, vs}, acc ->
            cond do
              boost and :rand.uniform() < 0.7 -> Map.put(acc, k, Enum.random(vs))
              boost and :rand.uniform() < 0.1 -> Map.put(acc, k, true)
              true -> acc
            end
          end)
        end
      end

    # sanity-weighted rows: copy a literal that the source compares against
    out =
      for {f, a} <- funs, function_exported?(mod, f, a), {row, i} <- Enum.with_index(rows) do
        args =
          case a do
            2 when f in [:review_row, :pressure_row] -> [row, row]
            2 -> [row, "src_path"]
            1 -> [row]
            3 when f == :pressure_branch -> [row, "src_path", i]
            3 -> [row, "src_path", %{}]
            4 -> [row, "src_path", i, %{}]
          end

        res =
          try do
            apply(mod, f, args)
          rescue
            e -> {:raised, e.__struct__}
          end

        {{f, a, i}, res}
      end

    {modname, {rows, Map.new(out)}}
  end

rows_by_mod = Map.new(results, fn {m, {rows, _}} -> {m, rows} end)
results = Map.new(results, fn {m, {_, r}} -> {m, r} end)

path = System.fetch_env!("P5J_SNAP")

case System.fetch_env!("P5J_MODE") do
  "snap" ->
    File.write!(path, :erlang.term_to_binary(results))
    File.write!(path <> ".rows", :erlang.term_to_binary(rows_by_mod))

    for {m, r} <- results do
      nn =
        r
        |> Map.values()
        |> Enum.count(
          &(&1 not in [nil, [], {:raised, ArgumentError}] and not match?({:raised, _}, &1))
        )

      IO.puts("#{m}: #{map_size(r)} results, #{nn} non-empty")
    end

  "check" ->
    old = :erlang.binary_to_term(File.read!(path))
    bad = for {m, r} <- results, old[m] != r, do: m
    IO.inspect(bad, label: "mismatched modules")
    IO.inspect(Map.keys(old) == Map.keys(results), label: "same modules")
end
