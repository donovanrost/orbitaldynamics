defmodule Orbital.Artifact.Spec.Equivalence do
  @moduledoc """
  Equivalence harness for converting a hand-written artifact contract to a spec.

  It answers two questions about a spec module `S` that replaces an old contract:

  1. **Schema.** `schema_diff/2` compares the schema derived from `S` with the checked-in
     `schemas/<name>.schema.json` (maps compare independent of key order; arrays do
     not). Every difference must be fixed or recorded in `refactor/DECISIONS.md`
     with the schema file regenerated.
  2. **Validator.** The old and new validators are run over a *corpus* and the accept/reject
     outcome and the set of error paths are compared. The corpus is every real artifact
     found in `study_results/` plus mutations generated from the spec: each required
     field dropped; a wrong-typed value per field; an out-of-vocabulary value per enum;
     a pattern/range violation per constrained field. Mutations recurse into nested
     objects and the first element of nested lists.

  Typical use, in an ExUnit test:

      artifacts = Equivalence.find_artifacts("study_results", &Equivalence.matches?(&1, MySpec))
      corpus = Equivalence.corpus(MySpec, artifacts)
      new = Equivalence.outcomes(corpus, &MySpec.issues/1)
      old = Equivalence.read_snapshot!("test/fixtures/equivalence/my_report.v1.json")
      report = Equivalence.compare(old, new, allow: [{:new_stricter, ~r/^type:\\$\\.time_scale/}])
      assert report.unexpected == []

  `snapshot`/`read_snapshot!` exist so the old validator can be deleted after
  conversion: record the old outcomes once with `write_snapshot!/3` (while the old code
  still exists) and compare the spec against the stored snapshot from then on.

  An *outcome* is `%{"accept" => boolean, "issues" => [[path, message], ...]}` with
  issues sorted and de-duplicated (the old validators emit them in reverse order and
  sometimes twice).

  Difference kinds, from `compare/3`:
    * `:new_stricter`: old accepted, new rejects; also both reject but the new one
      additionally flags the mutated path itself or a path below it, where the old
      validator never checked it;
    * `:new_looser`: old rejected, new accepts (almost always a bug in the spec);
    * `:old_crashed`: the old validator crashed on the mutated shape (its report is the
      generic "rejected malformed input safely" issue at `$`) and the new one names
      the real path. Informational, like messages;
    * `:path_refined`: both reject; the old error sat on the mutated field and the new one
      names a more specific path below it (for example `$.ids` becomes `$.ids[0]`).
      Informational, like messages;
    * `:path_mismatch`: both reject but the new validator reports a path the old one did not;
    * `:cascade_dropped`: both reject, the new paths are a strict subset of the old
      (the old validators kept checking dependent fields after a type error; the spec
      skips semantic checks once primitives fail). Informational, like messages;
    * `:message_mismatch`: same paths, different messages (reported, never unexpected
      unless `strict_messages: true`).
  """

  @type outcome :: %{String.t() => term()}

  @crash_message "schema validator rejected malformed input safely"

  # --- schema ----------------------------------------------------------------

  @doc """
  Deep-compares two JSON-like values and returns `[%{path: [...], expected: x, actual: y}]`.
  """
  @spec schema_diff(term(), term()) :: [map()]
  def schema_diff(expected, actual), do: diff(expected, actual, [])

  defp diff(same, same, _path), do: []

  defp diff(%{} = expected, %{} = actual, path) do
    keys = Enum.uniq(Map.keys(expected) ++ Map.keys(actual)) |> Enum.sort()

    Enum.flat_map(keys, fn key ->
      case {Map.fetch(expected, key), Map.fetch(actual, key)} do
        {{:ok, e}, {:ok, a}} -> diff(e, a, path ++ [key])
        {{:ok, e}, :error} -> [%{path: path ++ [key], expected: e, actual: :missing}]
        {:error, {:ok, a}} -> [%{path: path ++ [key], expected: :missing, actual: a}]
      end
    end)
  end

  defp diff(expected, actual, path)
       when is_list(expected) and is_list(actual) and length(expected) == length(actual) do
    expected
    |> Enum.zip(actual)
    |> Enum.with_index()
    |> Enum.flat_map(fn {{e, a}, i} -> diff(e, a, path ++ [i]) end)
  end

  defp diff(expected, actual, path) do
    if is_number(expected) and is_number(actual) and expected == actual,
      do: [],
      else: [%{path: path, expected: expected, actual: actual}]
  end

  # --- artifacts -------------------------------------------------------------

  @doc "True when `map` looks like an instance of `spec_module` (by `schema_contract` or `artifact_type`)."
  def matches?(%{} = map, spec_module) do
    spec = spec_module.__spec__()

    map["schema_contract"] == spec.contract or
      (is_binary(spec.family) and map["artifact_type"] == spec.family)
  end

  def matches?(_other, _spec_module), do: false

  @doc """
  Decodes every `*.json` file under `dir` and returns each map for which `matcher` is
  true, including maps nested anywhere inside a file. Duplicates are removed.
  """
  @spec find_artifacts(Path.t(), (map() -> boolean())) :: [map()]
  def find_artifacts(dir, matcher) when is_function(matcher, 1) do
    dir
    |> Path.join("**/*.json")
    |> Path.wildcard()
    |> Enum.sort()
    |> Enum.flat_map(fn file -> file |> File.read!() |> JSON.decode!() |> collect(matcher) end)
    |> Enum.uniq()
  end

  defp collect(%{} = map, matcher) do
    own = if matcher.(map), do: [map], else: []
    own ++ Enum.flat_map(Map.values(map), &collect(&1, matcher))
  end

  defp collect(list, matcher) when is_list(list), do: Enum.flat_map(list, &collect(&1, matcher))
  defp collect(_other, _matcher), do: []

  # --- corpus ----------------------------------------------------------------

  @doc """
  The labelled corpus: each base artifact (`"base:N"`) plus generated mutations of it.

  Labels: `drop:<path>`, `type:<path>`, `enum:<path>`, `pattern:<path>`, `range:<path>`,
  each suffixed `@N` with the base artifact index. Options: `:max_artifacts` (default 5,
  an evenly spaced sample of the base artifacts) and `:max_mutations` per base (default 4000).
  """
  @spec corpus(module(), [map()], keyword()) :: [{String.t(), map()}]
  def corpus(spec_module, artifacts, opts \\ []) do
    max = Keyword.get(opts, :max_mutations, 4000)

    artifacts
    |> sample(Keyword.get(opts, :max_artifacts, 5))
    |> Enum.with_index()
    |> Enum.flat_map(fn {artifact, index} ->
      mutations =
        spec_module.__spec__().fields
        |> mutate_fields(artifact, [], "$")
        |> Enum.take(max)
        |> Enum.map(fn {label, steps, op} ->
          {"#{label}@#{index}", apply_op(artifact, steps, op)}
        end)

      [{"base:#{index}", artifact} | mutations]
    end)
  end

  # Evenly spaced sample of at most `n` items, always including the first.
  defp sample(list, n) when length(list) <= n, do: list

  defp sample(list, n) do
    step = length(list) / n
    for i <- 0..(n - 1), do: Enum.at(list, trunc(i * step))
  end

  defp mutate_fields(fields, map, steps, path) when is_map(map) do
    Enum.flat_map(fields, fn field ->
      here = steps ++ [field.name]
      field_path = "#{path}.#{field.name}"
      value = Map.get(map, field.name)
      present? = Map.has_key?(map, field.name)

      drop =
        if field.required in [true, :standalone] and present?,
          do: [{"drop:#{field_path}", here, :delete}],
          else: []

      type_mutations =
        for {tag, bad} <- bad_values(field.type), do: {"#{tag}:#{field_path}", here, {:put, bad}}

      type_mutations ++ drop ++ descend(field.type, value, here, field_path)
    end)
  end

  defp mutate_fields(_fields, _value, _steps, _path), do: []

  defp descend({:object, fields, _}, %{} = value, steps, path),
    do: mutate_fields(fields, value, steps, path)

  defp descend({:nested, module, _}, %{} = value, steps, path),
    do: mutate_fields(module.__spec__().fields, value, steps, path)

  defp descend({:list_of, item, _}, [first | _], steps, path),
    do: descend(item, first, steps ++ [0], path <> "[0]")

  defp descend(_type, _value, _steps, _path), do: []

  defp bad_values({:string, _}), do: [{"type", 123}]
  defp bad_values({:stable_id, _}), do: [{"type", 123}, {"pattern", "not a stable id"}]
  defp bad_values({:integer, opts}), do: [{"type", "not_an_integer"}] ++ range_values(opts)
  defp bad_values({:number, opts}), do: [{"type", "not_a_number"}] ++ range_values(opts)
  defp bad_values({:boolean, _}), do: [{"type", "not_a_boolean"}]
  defp bad_values({:map, _}), do: [{"type", []}]
  defp bad_values({:list, _}), do: [{"type", "not_a_list"}]
  defp bad_values({:enum, _, _}), do: [{"type", 123}, {"enum", "__out_of_enum__"}]
  defp bad_values({:vector, _, _}), do: [{"type", "not_a_vector"}, {"type2", [1]}]
  defp bad_values({:list_of, item, _}), do: [{"type", "not_a_list"}] ++ item_values(item)
  defp bad_values({:map_of, _, _}), do: [{"type", []}]
  defp bad_values({kind, _, _}) when kind in [:object, :nested, :contract], do: [{"type", []}]
  defp bad_values({:one_of, _, _}), do: [{"type", []}]
  defp bad_values({:json_term, _}), do: []
  defp bad_values({:null, _}), do: [{"type", "not_null"}]

  defp item_values({:enum, _, _}), do: [{"enum", ["__out_of_enum__"]}]
  defp item_values({:stable_id, _}), do: [{"pattern", ["not a stable id"]}]
  defp item_values({:string, _}), do: [{"type2", [123]}]
  defp item_values({:number, _}), do: [{"type2", ["not_a_number"]}]
  defp item_values(_item), do: []

  defp range_values(opts) do
    low = if opts[:min], do: [{"range", opts[:min] - 1}], else: []
    high = if opts[:max], do: [{"range2", opts[:max] + 1}], else: []
    low ++ high
  end

  defp apply_op(artifact, steps, :delete), do: update_at(artifact, steps, :delete)
  defp apply_op(artifact, steps, {:put, value}), do: update_at(artifact, steps, {:put, value})

  defp update_at(map, [key], :delete) when is_map(map), do: Map.delete(map, key)
  defp update_at(map, [key], {:put, value}) when is_map(map), do: Map.put(map, key, value)

  defp update_at(map, [key | rest], op) when is_map(map),
    do: Map.update!(map, key, &update_at(&1, rest, op))

  defp update_at(list, [index | rest], op) when is_list(list) and is_integer(index),
    do: List.update_at(list, index, &update_at(&1, rest, op))

  @doc """
  An issue-producing function for contract `name` of `module`, through the public
  `Artifact.Contract.validate/3` path (so option handling, rescue and report shaping are
  included). Works for old hand-written contract modules and for spec modules alike.
  """
  @spec contract_issues(module(), String.t()) :: (map() -> [map()])
  def contract_issues(module, name) do
    fn artifact ->
      {_status, report} =
        Orbital.Artifact.Contract.validate(artifact, module, contract: name)

      report["errors"] ++ report["warnings"]
    end
  end

  # --- outcomes and comparison ---------------------------------------------------

  @doc "Runs `validate` (artifact -> issue list) over the corpus; returns `%{label => outcome}`."
  @spec outcomes([{String.t(), map()}], (map() -> [map()])) :: %{String.t() => outcome()}
  def outcomes(corpus, validate) when is_function(validate, 1) do
    Map.new(corpus, fn {label, artifact} -> {label, outcome(safe(validate, artifact))} end)
  end

  defp safe(validate, artifact) do
    validate.(artifact)
  rescue
    error ->
      [
        %{
          "severity" => "error",
          "path" => "$",
          "message" => "validator crashed: #{Exception.message(error)}"
        }
      ]
  end

  @doc "Builds an outcome from an issue list."
  def outcome(issues) do
    errors = for %{"severity" => "error"} = i <- issues, do: [i["path"], i["message"]]
    %{"accept" => errors == [], "issues" => errors |> Enum.uniq() |> Enum.sort()}
  end

  @doc """
  Compares `old` and `new` outcome maps. Returns `%{total:, agree:, differences:, unexpected:}`.

  Options: `:allow` (list of `{kind, regex}`: a difference of that kind whose label
  matches is expected) and `:strict_messages` (default false; when true message and
  cascade differences are unexpected too).
  """
  @spec compare(map(), map(), keyword()) :: map()
  def compare(old, new, opts \\ []) do
    allow = Keyword.get(opts, :allow, [])
    strict? = Keyword.get(opts, :strict_messages, false)

    differences =
      old
      |> Enum.sort()
      |> Enum.flat_map(fn {label, old_outcome} ->
        case label |> mutated_path() |> difference(old_outcome, Map.get(new, label)) do
          nil -> []
          {kind, detail} -> [%{label: label, kind: kind, detail: detail}]
        end
      end)

    unexpected =
      Enum.reject(differences, fn %{label: label, kind: kind} ->
        (kind in [:message_mismatch, :cascade_dropped, :old_crashed, :path_refined] and
           not strict?) or
          Enum.any?(allow, fn {allowed, regex} ->
            allowed == kind and Regex.match?(regex, label)
          end)
      end)

    %{
      total: map_size(old),
      agree: map_size(old) - length(differences),
      differences: differences,
      unexpected: unexpected
    }
  end

  # "type:$.a.b@3" -> "$.a.b"
  defp mutated_path(label) do
    case Regex.run(~r/^[a-z0-9]+:(.+)@\d+$/, label) do
      [_, path] -> path
      _ -> nil
    end
  end

  # True when `path` is the mutated path itself or lies below it ("$.a" -> "$.a[0]", "$.a.b").
  defp refines?(_path, nil), do: false

  defp refines?(path, mutated),
    do: path == mutated or String.starts_with?(path, [mutated <> ".", mutated <> "["])

  defp difference(_mutated, _old, nil), do: {:missing_in_new, nil}

  defp difference(mutated, old, new) do
    old_paths = old["issues"] |> Enum.map(&hd/1) |> Enum.uniq()
    new_paths = new["issues"] |> Enum.map(&hd/1) |> Enum.uniq()

    cond do
      old["accept"] and not new["accept"] ->
        {:new_stricter, new["issues"]}

      not old["accept"] and new["accept"] ->
        {:new_looser, old["issues"]}

      old_paths == ["$"] and [["$", @crash_message]] == old["issues"] ->
        {:old_crashed, new["issues"]}

      new_paths -- old_paths != [] and Enum.all?(new_paths -- old_paths, &refines?(&1, mutated)) ->
        if old_paths -- new_paths == [],
          do: {:new_stricter, new["issues"]},
          else:
            {:path_refined, %{old_only: old_paths -- new_paths, new_only: new_paths -- old_paths}}

      new_paths -- old_paths != [] ->
        {:path_mismatch, %{old_only: old_paths -- new_paths, new_only: new_paths -- old_paths}}

      old_paths -- new_paths != [] ->
        {:cascade_dropped, %{old_only: old_paths -- new_paths}}

      old["issues"] != new["issues"] ->
        {:message_mismatch, %{old: old["issues"], new: new["issues"]}}

      true ->
        nil
    end
  end

  # --- snapshots -----------------------------------------------------------------

  @doc "Records the outcomes of the old validator over the corpus to `path` (JSON, sorted keys)."
  def write_snapshot!(path, corpus, validate) do
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, corpus |> outcomes(validate) |> snapshot_json())
  end

  defp snapshot_json(outcomes) do
    body =
      outcomes
      |> Enum.sort()
      |> Enum.map_join(",\n", fn {label, outcome} ->
        "  #{JSON.encode!(label)}: #{JSON.encode!(outcome)}"
      end)

    "{\n" <> body <> "\n}\n"
  end

  @doc "Reads a snapshot written by `write_snapshot!/3`."
  def read_snapshot!(path), do: path |> File.read!() |> JSON.decode!()
end
