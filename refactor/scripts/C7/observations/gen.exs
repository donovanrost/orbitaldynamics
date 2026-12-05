Code.require_file("/private/tmp/claude-501/scratch/tr.exs")
Code.require_file("/private/tmp/claude-501/scratch/rules.exs")
Code.require_file("/Users/donovanrost/projects/ex-orbital-dynamics/.claude/worktrees/decomp-C7/refactor/scripts/C7/pretty_json.exs")

[out_dir | rest] = System.argv()
extra_path = List.first(rest)
base = "/private/tmp/claude-501/scratch/orig/packages/orbital_dynamics/lib/orbital_dynamics/validation/"
rows = "/private/tmp/claude-501/scratch/fixtures_keys.json" |> File.read!() |> JSON.decode!()
src0 = File.read!(base <> "artifact_observations.ex")
known = Regex.scan(~r/"([a-z0-9_.]+)" =>\s*\{__MODULE__\.(\w+), :(\w+)\}/, src0) |> Enum.map(fn [_, c, _, _] -> c end) |> MapSet.new()
runtime_only = ~w(resource_state_trace.v1 downlink_link_budget.v1 authority_context.v1 local_search_optimization_certificate.v1)
contract_of = fn r ->
  c = r["inputs"]["contract"]
  m = case r["model_id"] do "artifact." <> rest -> rest; _ -> nil end
  cond do
    c -> c
    m && MapSet.member?(known, m) -> m
    true -> nil
  end
end
need = rows |> Enum.map(fn r -> {contract_of.(r), r["keys"]} end) |> Enum.reject(fn {c, _} -> is_nil(c) or c in runtime_only end) |> Enum.group_by(&elem(&1, 0), &elem(&1, 1)) |> Map.new(fn {c, ks} -> {c, ks |> List.flatten() |> Enum.uniq()} end)
extra = if extra_path && File.exists?(extra_path), do: extra_path |> File.read!() |> JSON.decode!(), else: %{}
need = Map.merge(need, extra, fn _c, a, b -> Enum.uniq(a ++ b) end)
src = File.read!(base <> "artifact_observations.ex")
mods = Regex.scan(~r/"([a-z0-9_.]+)" =>\s*\{__MODULE__\.(\w+), :(\w+)\}/, src) |> Map.new(fn [_, c, m, f] -> {c, {m, f}} end)

builtin = ~w(pressure get get_default or member length if gt eq neq map_size not join sort uniq sum at first last wrap keys values drop frequencies reject_nil only_binaries only_numbers pluck pluck_count pluck_eq pluck_path pluck_first_of flat_list_values flat_wrap flat_map_rows pred_count pred_filter pred_reject pred_find named_count named_filter named_reject named_find fn list bor band lt gte sub max_number add string_length field_of embedded_observations)

defmodule Emit do
  def top({:path, :root, segs}) when segs != [], do: Enum.join(segs, ".")
  def top(e), do: expr(e)
  def expr({:path, :root, segs}), do: "$." <> Enum.join(segs, ".")
  def expr({:path, {:var, v}, segs}), do: Enum.join(["$" <> Atom.to_string(v) | segs], ".")
  def expr({:lit, v}) when is_binary(v) do
    if String.starts_with?(v, "$"), do: %{"lit" => v}, else: v
  end
  def expr({:lit, v}) when is_number(v) or is_boolean(v) or is_nil(v), do: v
  def expr({:lit, v}) when is_list(v) do
    if Enum.all?(v, &(is_number(&1) or (is_binary(&1) and not String.starts_with?(&1, "$")))), do: v, else: %{"lit" => v}
  end
  def expr({:lit, v}), do: %{"lit" => v}
  def expr({:op, n, args}), do: %{n => Enum.map(args, &expr/1)}
  def expr({:unknown, s}), do: raise("unknown expr: #{s}")
end

defmodule Gen do
  def final_kvs(stmts, last) do
    case last do
      {:%{}, _, kvs} -> {kvs, false}
      {:compact_validation_map, _, [{:%{}, _, kvs}]} -> {kvs, true}
      {{:., _, [{:__aliases__, _, [:Map]}, :merge]}, _, [{:base_observations, _, _}, {:%{}, _, kvs2}]} ->
        {:=, _, [_, {:%{}, _, kvs1}]} = Enum.find(stmts, &match?({:=, _, [{:base_observations, _, _}, _]}, &1))
        {kvs1 ++ kvs2, false}
    end
  end
  def vars_in({:path, {:var, v}, _}, acc), do: MapSet.put(acc, v)
  def vars_in({:op, _, args}, acc), do: Enum.reduce(args, acc, &vars_in/2)
  def vars_in(_, acc), do: acc
  def ops_in({:op, n, args}, acc), do: Enum.reduce(args, MapSet.put(acc, n), &ops_in/2)
  def ops_in(_, acc), do: acc
  def closure(exprs, vars) do
    start = Enum.reduce(exprs, MapSet.new(), &vars_in/2)
    loop(MapSet.to_list(start), start, vars)
  end
  defp loop([], seen, _), do: seen
  defp loop([v | rest], seen, vars) do
    new = case Map.fetch(vars, v) do
      {:ok, e} -> vars_in(e, MapSet.new()) |> MapSet.difference(seen)
      :error -> MapSet.new()
    end
    loop(rest ++ MapSet.to_list(new), MapSet.union(seen, new), vars)
  end
end


# ---- pressure rules from candidate_refresh ----
{:ok, cr_ast} = Code.string_to_quoted(File.read!(base <> "artifact_observations/candidate_refresh.ex"))
{_, cr_defs} = Macro.prewalk(cr_ast, [], fn
  {:defp, _, [{n, _, [{:=, _, [{:%{}, _, []}, {:summary, _, _}]}]}, [do: body]]} = node, acc -> {node, [{Atom.to_string(n), body} | acc]}
  node, acc -> {node, acc}
end)
cr_defs = Enum.reverse(cr_defs)
convertible = Enum.reduce_while(1..20, Enum.map(cr_defs, &elem(&1, 0)), fn _, known ->
  ok = for {n, b} <- cr_defs, n in known, match?({:ok, _}, Rules.convert(n, b, known)), do: n
  if length(ok) == length(known), do: {:halt, ok}, else: {:cont, ok}
end)
pressure_rules = for {n, b} <- cr_defs, n in convertible, into: %{} do
  {:ok, r} = Rules.convert(n, b, convertible)
  {String.trim_trailing(n, "?"), r}
end
rule_fn_names = MapSet.new(convertible)
rewrite = fn rewrite, e ->
  case e do
    {:op, name, [arg]} -> if MapSet.member?(rule_fn_names, name), do: {:op, "pressure", [rewrite.(rewrite, arg), {:lit, String.trim_trailing(name, "?")}]}, else: {:op, name, [rewrite.(rewrite, arg)]}
    {:op, name, args} -> {:op, name, Enum.map(args, &rewrite.(rewrite, &1))}
    other -> other
  end
end
File.mkdir_p!(out_dir)
all_ops = for {c, keys} <- Enum.sort(need), reduce: MapSet.new() do
  acc ->
    {m, f} = Map.fetch!(mods, c)
    file = base <> "artifact_observations/" <> Macro.underscore(m) <> ".ex"
    defs = Run.builders(file)
    body = defs |> Enum.find(fn {n, _} -> Atom.to_string(n) == f end) |> elem(1)
    {env, last} = Run.eval_builder(body)
    stmts = case body do {:__block__, _, s} -> s; s -> [s] end
    {kvs, compact} = Gen.final_kvs(stmts, last)
    order = Map.get(env, :order, [])
    vars = for {{:def, v}, e} <- env, into: %{}, do: {v, e}
    vars = Map.new(vars, fn
      {v, e} when false -> {v, e}
      {v, {:op, "embedded_score_term_report_observations", _}} -> {v, {:op, "embedded_observations", [{:lit, "score_term_report.v1"}, {:path, :root, ["score_term_report"]}]}}
      other -> other
    end)
    vars = Map.new(vars, fn {v, e} -> {v, rewrite.(rewrite, e)} end)
    var_env = env |> Enum.reject(fn {k, _} -> match?({:def, _}, k) or k == :order end) |> Map.new()
    obs = Map.new(kvs, fn {k, v} -> {k, rewrite.(rewrite, T.tr(v, var_env))} end)
    missing = keys -- Map.keys(obs)
    if missing != [], do: raise("#{c}: keys not produced: #{inspect(missing)}")
    sel = Map.take(obs, keys)
    clo = Gen.closure(Map.values(sel), vars)
    var_list = for v <- order, v in clo, do: [Atom.to_string(v), Emit.expr(vars[v])]
    for [_, e] <- var_list, do: e
    doc = %{
      "contract" => c,
      "compact" => compact,
      "vars" => Enum.map(var_list, fn [n, e] -> %{"name" => n, "expr" => e} end),
      "observations" => Map.new(sel, fn {k, e} -> {k, Emit.top(e)} end)
    }
    doc = if compact, do: doc, else: Map.delete(doc, "compact")
    doc = if var_list == [], do: Map.delete(doc, "vars"), else: doc
    File.write!(Path.join(out_dir, c <> ".json"), C7.PrettyJson.encode(doc))
    ops = Enum.reduce(Map.values(sel), MapSet.new(), &Gen.ops_in/2)
    ops = Enum.reduce(for(v <- clo, do: vars[v]), ops, &Gen.ops_in/2)
    # named predicate/ fn helper names referenced by named_* ops
    named = for {:op, "named_" <> _, [_, {:lit, h}]} <- Enum.flat_map(Map.values(sel) ++ Enum.map(clo, &vars[&1]), fn e -> (fn f, e -> f.(f, e) end).(fn f, {:op, n, args} = x -> [x | Enum.flat_map(args, &f.(f, &1))]; _f, _ -> [] end, e) end), do: h
    acc |> MapSet.union(ops) |> MapSet.union(MapSet.new(named))
end

helpers = all_ops |> MapSet.to_list() |> Enum.reject(&(&1 in builtin)) |> Enum.sort()
File.write!(Path.join(out_dir, "_pressure_rules.json"), C7.PrettyJson.encode(pressure_rules))
File.write!(Path.join(out_dir, "_rule_names.txt"), Enum.join(convertible, "\n"))
File.write!(Path.join(out_dir, "_helper_ops.txt"), Enum.join(helpers, "\n"))
IO.puts("contracts: #{map_size(need)}; helper ops: #{length(helpers)}")
IO.puts(Enum.join(helpers, " "))
