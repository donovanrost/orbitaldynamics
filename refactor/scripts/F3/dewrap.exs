# F3 step 4a: remove pure forwarding wrappers `def w(a, b), do: Q.f(a, b)` from the timeline modules.
# Local and external callers (lib and test, both packages) are repointed to `Q.f(...)`.
opts = [literal_encoder: &{:ok, {:__block__, &2, [&1]}}, token_metadata: true, unescape: false, columns: true, emit_warnings: false]
targets = System.argv()
fmt = fn ast, comments -> (Code.quoted_to_algebra(ast, comments: comments, escape: false) |> Inspect.Algebra.format(98) |> IO.iodata_to_binary()) <> "\n" end
head_of = fn {:when, _, [h, _]} -> h; h -> h end
strip = fn args -> Macro.to_string(Macro.prewalk(args, fn {a, _, c} when is_atom(c) -> {a, [], nil}; {a, _, b} -> {a, [], b}; n -> n end)) end
all_files = Path.wildcard("packages/*/lib/**/*.ex") ++ Path.wildcard("packages/*/test/**/*.{ex,exs}")
total =
  for path <- targets, reduce: 0 do
    count ->
      src = File.read!(path)
      {ast, comments} = Code.string_to_quoted_with_comments!(src, opts)
      {:defmodule, dm, [{:__aliases__, _, mp} = name, [{dok, {:__block__, bm, forms}}]]} = ast
      mod = Enum.join(mp, ".")
      # single-clause forwarding wrappers
      by_key = Enum.group_by(for({k, _, [_h | _]} = f <- forms, k in [:def, :defp], do: f), fn {_, _, [h | _]} -> {n, _, a} = head_of.(h); {n, length(a || [])} end)
      wrappers =
        for {{w, ar} = key, [{_k, _, [head, [{{:__block__, _, [:do]}, body}]]}]} <- by_key, ar > 0,
            {^w, _, hargs} = head_of.(head), not match?({:when, _, _}, head),
            Enum.all?(hargs, fn {v, _, c} -> is_atom(v) and is_atom(c); _ -> false end),
            {{:., _, [{:__aliases__, _, qp}, f]}, _, cargs} <- [body],
            strip.(hargs) == strip.(cargs),
            Enum.join(qp, ".") != mod, into: %{} do
          {key, {qp, f}}
        end
      if wrappers == %{} do
        count
      else
        # drop wrappers (with directly preceding @doc/@spec)
        {kept, _} =
          forms |> Enum.reverse() |> Enum.reduce({[], false}, fn form, {acc, drop_docs} ->
            case form do
              {k, _, [h | _]} when k in [:def, :defp] ->
                {n, _, a} = head_of.(h)
                if Map.has_key?(wrappers, {n, length(a || [])}), do: {acc, true}, else: {[form | acc], false}
              {:@, _, [{d, _, _}]} when d in [:doc, :spec] and drop_docs -> {acc, true}
              _ -> {[form | acc], false}
            end
          end)
        rewrite = fn forms2 ->
          Macro.prewalk(forms2, fn
            {:&, am, [{:/, sm, [{w, _, ctx}, {:__block__, _, [ar]}]}]} = n when is_atom(w) and is_atom(ctx) ->
              case wrappers[{w, ar}] do nil -> n; {qp, f} -> {:&, am, [{:/, sm, [{{:., [], [{:__aliases__, [], qp}, f]}, [no_parens: true], []}, {:__block__, [], [ar]}]}]} end
            {:|>, pm, [lhs, {w, m, args}]} = n when is_atom(w) and is_list(args) ->
              case wrappers[{w, length(args) + 1}] do nil -> n; {qp, f} -> {:|>, pm, [lhs, {{:., [], [{:__aliases__, [], qp}, f]}, m, args}]} end
            {w, m, args} = n when is_atom(w) and is_list(args) and args != [] ->
              case wrappers[{w, length(args)}] do nil -> n; {qp, f} -> {{:., [], [{:__aliases__, [], qp}, f]}, m, args} end
            n -> n
          end)
        end
        kept = rewrite.(kept)
        File.write!(path, fmt.({:defmodule, dm, [name, [{dok, {:__block__, bm, kept}}]]}, comments))
        # external callers
        for f <- all_files, f != path, t = File.read!(f), String.contains?(t, mod) do
          new = Enum.reduce(wrappers, t, fn {{w, _}, {qp, fn_}}, acc ->
            acc
            |> then(&Regex.replace(~r/\b#{Regex.escape(mod)}\.#{Regex.escape(Atom.to_string(w))}\(/, &1, Enum.join(qp, ".") <> ".#{fn_}("))
            |> then(&Regex.replace(~r/&#{Regex.escape(mod)}\.#{Regex.escape(Atom.to_string(w))}\/(\d)/, &1, "&" <> Enum.join(qp, ".") <> ".#{fn_}/\\1"))
          end)
          if new != t, do: File.write!(f, new)
        end
        count + map_size(wrappers)
      end
  end
IO.puts("wrappers removed: #{total}")
