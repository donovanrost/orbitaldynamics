# G4a: split packages/orbital_dynamics/lib/orbital_dynamics.ex into the thin facade, the compat
# shim for test callers (test/support/facade_compat.ex) and the machine-readable removal lists.
#
# Run from packages/orbital_dynamics (so the compiled project is loadable):
#
#     mix run --no-start ../../refactor/scripts/G4a/facade_split.exs
#
# The original facade is saved to refactor/scripts/G4a/orbital_dynamics.original.ex.txt on the
# first run; later runs read that copy, so the script is replayable.

root = Path.expand("../../..", __DIR__)
dyn = Path.join(root, "packages/orbital_dynamics")
facade_path = Path.join(dyn, "lib/orbital_dynamics.ex")
orig_copy = Path.join(__DIR__, "orbital_dynamics.original.ex.txt")

unless File.exists?(orig_copy), do: File.cp!(facade_path, orig_copy)
src = File.read!(orig_copy)
lines = String.split(src, "\n")

kept_public = ~w(artifact_contracts artifact_json_schema artifact_json_schema_bundle
                 capability_catalog capability_catalog_artifact run_study
                 schema_validation_report validate_artifact)a
kept_private = ~w(json_safe_capability_key json_safe_capability_value optimizer_capabilities
                  with_handoff_artifacts)a

{:ok, ast} = Code.string_to_quoted(src, columns: true, token_metadata: true)
{:defmodule, _, [_, [do: {:__block__, _, body}]]} = ast

end_line = fn node ->
  meta = elem(node, 1)

  cond do
    meta[:end] -> meta[:end][:line]
    meta[:end_of_expression] -> meta[:end_of_expression][:line]
    true -> meta[:line]
  end
end

# Group the module body into items: {:attrs, ...} accumulate and attach to the following def.
items =
  body
  |> Enum.with_index()
  |> Enum.map(fn {node, idx} -> {node, idx} end)

defs =
  items
  |> Enum.filter(fn {node, _} -> match?({kind, _, _} when kind in [:def, :defp], node) end)
  |> Enum.map(fn {{kind, meta, [head | rest]} = node, idx} ->
    guarded = match?({:when, _, _}, head)
    head = case head do {:when, _, [h | _]} -> h; h -> h end
    {name, _, args} = head
    args = args || []

    # Find the start line including directly preceding @doc/@spec attributes and comments.
    start =
      Enum.reduce_while((idx - 1)..0//-1, meta[:line], fn i, acc ->
        {n, _} = Enum.at(items, i)

        case n do
          {:@, m, _} -> {:cont, m[:line]}
          _ -> {:halt, acc}
        end
      end)

    # include preceding comment lines
    start =
      Enum.reduce_while((start - 2)..0//-1, start, fn li, acc ->
        l = Enum.at(lines, li) |> String.trim()
        if String.starts_with?(l, "#"), do: {:cont, li + 1}, else: {:halt, acc}
      end)

    defaults = Enum.count(args, &match?({:"\\\\", _, _}, &1))
    arity = length(args)

    %{
      kind: kind,
      name: name,
      arity: arity,
      min_arity: arity - defaults,
      start: start,
      line: meta[:line],
      stop: end_line.(node),
      args: args,
      guarded: guarded,
      rest: rest
    }
  end)


removed =
  Enum.reject(defs, fn d ->
    (d.kind == :def and d.name in kept_public) or (d.kind == :defp and d.name in kept_private)
  end)

kept = defs -- removed
slice = fn from, to -> lines |> Enum.slice((from - 1)..(to - 1)) |> Enum.join("\n") end
IO.puts("defs #{length(defs)}, kept #{length(kept)}, removed clauses #{length(removed)}")

# ---- alias table -------------------------------------------------------------------------------
alias_entries =
  body
  |> Enum.filter(&match?({:alias, _, _}, &1))
  |> Enum.flat_map(fn
    {:alias, _, [{{:., _, [{:__aliases__, _, base}, :{}]}, _, subs}]} ->
      for {:__aliases__, _, parts} <- subs, do: {Module.concat(base ++ parts), List.last(parts)}

    {:alias, _, [{:__aliases__, _, parts}]} ->
      [{Module.concat(parts), List.last(parts)}]

    {:alias, _, [{:__aliases__, _, parts}, [as: {:__aliases__, _, [as]}]]} ->
      [{Module.concat(parts), as}]
  end)

alias_map = Map.new(alias_entries, fn {mod, short} -> {short, mod} end)

expand = fn
  {:__aliases__, _, [first | rest]} ->
    case Map.fetch(alias_map, first) do
      {:ok, mod} -> Module.concat([mod | rest])
      :error -> Module.concat([first | rest])
    end

  _ ->
    nil
end

# ---- classify removed public defs ----------------------------------------------------------------
param_var = fn
  {:"\\\\", _, [inner, _]} -> inner
  other -> other
end

var_of = fn arg ->
  case param_var.(arg) do
    {:=, _, [_, {name, _, ctx}]} when is_atom(name) and is_atom(ctx) -> name
    {:=, _, [{name, _, ctx}, _]} when is_atom(name) and is_atom(ctx) -> name
    {name, _, ctx} when is_atom(name) and is_atom(ctx) -> name
    _ -> nil
  end
end

by_key =
  removed
  |> Enum.filter(&(&1.kind == :def))
  |> Enum.group_by(& &1.name)

classify = fn name, clauses ->
  with [d] <- clauses,
       false <- d.guarded,
       [[do: call]] <- d.rest,
       {{:., _, [mod_ast, fun]}, _, call_args} <- call,
       mod when not is_nil(mod) <- expand.(mod_ast),
       params = Enum.map(d.args, var_of),
       false <- Enum.any?(params, &is_nil/1),
       true <- Enum.map(call_args, &var_of.(&1)) == params do
    for arity <- d.min_arity..d.arity do
      {{name, arity}, {mod, fun, arity}}
    end
  else
    _ -> :nondirect
  end
end

{direct, nondirect} =
  Enum.reduce(by_key, {%{}, %{}}, fn {name, clauses}, {dir, non} ->
    case classify.(name, clauses) do
      :nondirect ->
        text = clauses |> Enum.map(fn d -> slice.(d.line, d.stop) end) |> Enum.join("\n")

        arities =
          clauses |> Enum.flat_map(fn d -> d.min_arity..d.arity end) |> Enum.uniq()

        {dir, Enum.reduce(arities, non, &Map.put(&2, {name, &1}, text))}

      list ->
        {Enum.into(list, dir), non}
    end
  end)

# Verify each direct target is a real exported function; demote the ones that are not.
{direct, demoted} =
  Enum.split_with(direct, fn {_old, {mod, fun, arity}} ->
    Code.ensure_loaded?(mod) and function_exported?(mod, fun, arity)
  end)

direct = Map.new(direct)

nondirect =
  Enum.reduce(demoted, nondirect, fn {{name, arity}, _}, acc ->
    d = by_key[name] |> hd()
    Map.put(acc, {name, arity}, slice.(d.line, d.stop))
  end)

IO.puts("direct: #{map_size(direct)}, nondirect: #{map_size(nondirect)} (demoted #{length(demoted)})")

fmt_key = fn {n, a} -> "{#{inspect(n)}, #{a}}" end

direct_text =
  direct
  |> Enum.sort()
  |> Enum.map(fn {old, {m, f, a}} ->
    "  #{fmt_key.(old)} => {#{inspect(m)}, #{inspect(f)}, #{a}}"
  end)
  |> Enum.join(",\n")

File.write!(
  Path.join(root, "refactor/analysis/G4a_facade_removed.exs"),
  """
  # G4a: facade functions removed from OrbitalDynamics, with their package-API replacement.
  #
  #     {old_fun, arity} => {Module, fun, arity}
  #
  # Every entry is a pure argument-forwarding delegation (same arguments, same order), so G4b can
  # rewrite `OrbitalDynamics.FacadeCompat.old(args)` to `Module.fun(args)` mechanically. Modules
  # are the CURRENT names (OrbitalDynamics.* until R3; see refactor/renames/). Functions that were
  # NOT a pure delegation (pipelines, argument changes, multi-clause) are in
  # refactor/analysis/G4a_facade_removed_nondirect.exs with their original source.
  %{
  #{direct_text}
  }
  """
)

non_text =
  nondirect
  |> Enum.sort()
  |> Enum.map(fn {old, text} ->
    "  # " <> String.replace(fmt_key.(old), "\n", " ") <> "\n  " <> fmt_key.(old) <> " =>\n" <>
      (inspect(text, printable_limit: :infinity) |> then(&"    #{&1}"))
  end)
  |> Enum.join(",\n")

File.write!(
  Path.join(root, "refactor/analysis/G4a_facade_removed_nondirect.exs"),
  """
  # G4a: removed facade functions that are NOT a pure argument-forwarding delegation.
  #
  #     {old_fun, arity} => original definition source (all clauses of that function)
  #
  # G4b retargets these by hand: read the source, call the package API(s) it composes, and keep the
  # test intent. Until then the callers use OrbitalDynamics.FacadeCompat (test/support).
  %{
  #{non_text}
  }
  """
)

# ---- write thin facade -----------------------------------------------------------------------------
kept_pub = Enum.filter(kept, &(&1.kind == :def)) |> Enum.sort_by(& &1.start)
kept_priv = Enum.filter(kept, &(&1.kind == :defp)) |> Enum.sort_by(& &1.start)
kept_text = Enum.map(kept_pub ++ kept_priv, &slice.(&1.start, &1.stop))

attr_line = Enum.find(lines, &String.starts_with?(&1, "  @review_handoff_artifacts"))

# the attribute and its comment travel with the private helpers: the helper slices already start at
# the attribute/comment (start was extended upward), so no separate emission is needed.
_ = attr_line

used_text = Enum.join(kept_text, "\n")

used_aliases = fn text ->
  alias_entries
  |> Enum.filter(fn {_mod, short} -> Regex.match?(~r/(?<![\w.])#{short}(?![\w])/, text) end)
  |> Enum.uniq()
  |> Enum.sort_by(fn {mod, _} -> inspect(mod) end)
end

alias_line = fn {mod, short} ->
  if List.last(Module.split(mod)) == to_string(short),
    do: "  alias #{inspect(mod)}",
    else: "  alias #{inspect(mod)}, as: #{short}"
end

facade =
  """
  defmodule OrbitalDynamics do
    @moduledoc \"\"\"
    The thin top-level facade of the distribution package.

    Each package's modules are its API (see `refactor/PLAN.md`). This module keeps only what has no
    lower owner: artifact validation, the schema export entry points, the capability catalogue
    that aggregates every package's capabilities, and the study entry point. The catalogue
    aggregation itself is `Orbital.Artifact.Catalog` over the `:artifact_catalogs` registered by
    every package, including `OrbitalDynamics.Contracts.CentralCatalog` and
    `OrbitalDynamics.SpecCatalog` of this package.
    \"\"\"

  #{used_aliases.(used_text) |> Enum.map(alias_line) |> Enum.join("\n")}

  #{used_text}
  end
  """

File.write!(Path.join(dyn, "lib/orbital_dynamics.ex"), facade)

# ---- write compat shim ----------------------------------------------------------------------------
removed_sorted = Enum.sort_by(removed, & &1.line)
compat_body = removed_sorted |> Enum.map(&slice.(&1.line, &1.stop)) |> Enum.join("\n\n")

compat =
  """
  defmodule OrbitalDynamics.FacadeCompat do
    @moduledoc \"\"\"
    TEMPORARY test-only shim (G4a): the facade functions removed from `OrbitalDynamics`, with their
    original bodies, so the tests that called them keep compiling and passing. G4b1/2/3 retarget
    every caller to the real package API (see `refactor/analysis/G4a_facade_removed.exs` and
    `G4a_facade_removed_nondirect.exs`) and then delete this module.
    \"\"\"

  #{used_aliases.(compat_body) |> Enum.map(alias_line) |> Enum.join("\n")}

  #{compat_body}
  end
  """

File.mkdir_p!(Path.join(dyn, "test/support"))
File.write!(Path.join(dyn, "test/support/facade_compat.ex"), compat)

File.write!(
  Path.join(root, "refactor/scripts/G4a/removed_names.txt"),
  removed |> Enum.filter(&(&1.kind == :def)) |> Enum.map(&to_string(&1.name)) |> Enum.uniq() |> Enum.sort() |> Enum.join("\n") |> Kernel.<>("\n")
)

IO.puts("wrote facade, compat, analysis")
