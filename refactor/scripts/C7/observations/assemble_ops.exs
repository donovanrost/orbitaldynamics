head = File.read!("ops_head.ex")
helpers = File.read!("helpers_out.ex")
{:ok, ast} = Code.string_to_quoted("defmodule X do\n" <> helpers <> "\nend")
{_, defs} = Macro.prewalk(ast, MapSet.new(), fn
  {:def, _, [{:when, _, [{n, _, a}, _]}, _]} = node, acc -> {node, MapSet.put(acc, {n, length(a)})}
  {:def, _, [{n, _, a}, _]} = node, acc when is_atom(n) -> {node, MapSet.put(acc, {n, length(a || [])})}
  node, acc -> {node, acc}
end)
lit = defs |> Enum.sort() |> inspect(limit: :infinity, charlists: :as_lists)
head = String.replace(head, "__HELPERS__", lit)
body = helpers |> String.split("\n") |> Enum.map(&(if &1 == "", do: "", else: "  " <> &1)) |> Enum.join("\n")
File.write!("/Users/donovanrost/projects/ex-orbital-dynamics/.claude/worktrees/decomp-C7/packages/orbital_evidence/lib/orbital/evidence/observations/ops.ex", head <> body <> "end\n")
