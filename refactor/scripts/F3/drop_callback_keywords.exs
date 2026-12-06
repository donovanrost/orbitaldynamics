# F3 step 3: remove `callbacks` keyword-list threading from DiffRow and IntegrityAnnotation.
# Wrapper `defp w(args, callbacks), do: apply(Keyword.fetch!(callbacks, :k), [args])` calls become
# direct calls to the module that owns the function; every other `callbacks` parameter is dropped.
opts = [literal_encoder: &{:ok, {:__block__, &2, [&1]}}, token_metadata: true, unescape: false, columns: true, emit_warnings: false]
tl = "OrbitalDynamics.Timeline"
norm = [:OrbitalDynamics, :Activity, :Normalize]
enc = [:Orbital, :Artifact, :Encoding]
diff = [:OrbitalDynamics, :Timeline, :Diff]
rows = [:OrbitalDynamics, :Timeline, :Rows]
config = %{
  "packages/orbital_planning/lib/orbital_dynamics/timeline/integrity_annotation.ex" => %{
    list_value: {norm, :list_value}, issue: {[:OrbitalDynamics, :Timeline, :IntegrityIssuePolicy], :issue}, compact_map: {enc, :compact_map}
  },
  "packages/orbital_planning/lib/orbital_dynamics/timeline/diff_row.ex" => %{
    activity_context: {norm, :activity_context}, approval_protected?: {rows, :approval_protected?},
    approval_transition: {[:OrbitalDynamics, :Timeline, :Transition], :approval_transition}, changed_fields: {rows, :changed_fields},
    compact_map: {enc, :compact_map}, delta: {norm, :delta}, diff_dependency_context: {diff, :diff_dependency_context},
    diff_invalid_activity_input_context: {diff, :diff_invalid_activity_input_context}, diff_protection_context: {diff, :diff_protection_context},
    diff_schedule_context: {diff, :diff_schedule_context}, preservation_sensitive_source?: {rows, :preservation_sensitive_source?},
    review_significant_change?: {rows, :review_significant_change?}, status_transition: {[:OrbitalDynamics, :Timeline, :Transition], :status_transition},
    timeline_integrity_review?: {rows, :timeline_integrity_review?}, diff_required_operator_action: {diff, :diff_required_operator_action},
    diff_reason: {diff, :diff_reason}, transition_requires_operator_review?: {diff, :transition_requires_operator_review?}
  }
}
_ = tl
cb_var? = fn
  {v, _, ctx} when v in [:callbacks, :_callbacks] and is_atom(ctx) -> true
  _ -> false
end
for {path, keys} <- config do
  {ast, comments} = Code.string_to_quoted_with_comments!(File.read!(path), opts)
  {:defmodule, dm, [name, [{dok, {:__block__, bm, forms}}]]} = ast
  head_of = fn {:when, _, [h, _]} -> h; h -> h end
  # wrappers: defp w(a.., callbacks), do: apply(Keyword.fetch!(callbacks, :k), [..])
  wrappers =
    for {:defp, _, [head, body]} <- forms, {w, _, hargs} = head_of.(head), hargs != nil, cb_var?.(List.last(hargs)),
        key = Macro.prewalk(body, nil, fn {:apply, _, [{{:., _, [{:__aliases__, _, [:Keyword]}, :fetch!]}, _, [_, {:__block__, _, [k]}]} | _]} = n, nil -> {n, k}; n, a -> {n, a} end) |> elem(1),
        key != nil, into: %{} do
      {{w, length(hargs)}, key}
    end
  wrapper_keys = Map.keys(wrappers)
  s_keys =
    for {k, _, [head | _]} <- forms, k in [:def, :defp], {w, _, hargs} = head_of.(head), hargs != nil, cb_var?.(List.last(hargs)), {w, length(hargs)} not in wrapper_keys, into: MapSet.new(), do: {w, length(hargs)}
  IO.puts("#{path}: wrappers #{length(wrapper_keys)} callbacks-fns #{MapSet.size(s_keys)}")
  forms = Enum.reject(forms, fn
    {:defp, _, [head, _]} -> {w, _, hargs} = head_of.(head); hargs != nil and {w, length(hargs)} in wrapper_keys
    _ -> false
  end)
  rewrite_call = fn {fun, m, args} = n, extra ->
    arity = length(args) + extra
    cond do
      args != [] and {fun, arity} in wrapper_keys and cb_var?.(List.last(args)) ->
        {mod, f} = keys[wrappers[{fun, arity}]]
        {{:., [], [{:__aliases__, [], mod}, f]}, m, Enum.drop(args, -1)}
      args != [] and {fun, arity} in s_keys and cb_var?.(List.last(args)) -> {fun, m, Enum.drop(args, -1)}
      true -> n
    end
  end
  skip = Map.new([:def, :defp, :defmodule, :alias, :@, :=, :|>, :&, :fn, :__block__, :%{}, :{}], &{&1, true})
  forms = Enum.map(forms, fn form ->
    form = Macro.prewalk(form, fn
      {k, m, [head | rest]} when k in [:def, :defp] ->
        {guard, h} = case head do {:when, wm, [h, g]} -> {{wm, g}, h}; h -> {nil, h} end
        {fname, hm, hargs} = h
        hargs = hargs || []
        if hargs != [] and cb_var?.(List.last(hargs)) and {fname, length(hargs)} in s_keys do
          nh = {fname, hm, Enum.drop(hargs, -1)}
          g2 = case guard do
            nil -> nil
            {wm, {:is_list, _, [v]}} -> if cb_var?.(v), do: nil, else: {wm, {:is_list, [], [v]}}
            {wm, {:and, am, [l, r]}} -> {wm, {:and, am, [l, r]}}
            other -> other
          end
          {k, m, [if(g2, do: {:when, elem(g2, 0), [nh, elem(g2, 1)]}, else: nh) | rest]}
        else
          {k, m, [head | rest]}
        end
      {:|>, pm, [lhs, {fun, fm, args}]} when is_atom(fun) and is_list(args) and not is_map_key(skip, fun) ->
        case rewrite_call.({fun, fm, args}, 1) do
          {{:., _, _} = d, m2, a2} -> {:|>, pm, [lhs, {d, m2, a2}]}
          {f2, m2, a2} -> {:|>, pm, [lhs, {f2, [{:f3_done, true} | m2], a2}]}
        end
      {fun, m, args} = n when is_atom(fun) and is_list(args) and not is_map_key(skip, fun) ->
        if Keyword.get(m, :f3_done), do: n, else: rewrite_call.(n, 0)
      n -> n
    end)
    form
  end)
  new = {:defmodule, dm, [name, [{dok, {:__block__, bm, forms}}]]}
  File.write!(path, (Code.quoted_to_algebra(new, comments: comments, escape: false) |> Inspect.Algebra.format(98) |> IO.iodata_to_binary()) <> "\n")
end
