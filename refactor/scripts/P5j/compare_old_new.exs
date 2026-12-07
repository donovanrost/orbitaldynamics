# P5j: targeted old-vs-new comparison for the sparse families. Loads the pre-conversion source of a
# module (from git ref P5J_REF, default HEAD) under an Old. prefix and compares pressure_event/2 and
# pressure_branch/3 on dense random rows. usage: mix run compare_old_new.exs <module file basename>...
ref = System.get_env("P5J_REF", "HEAD")
:rand.seed(:exsss, {5, 6, 7})

for base <- System.argv() do
  path = "lib/orbital/replanning_evidence/#{base}.ex"

  {old_src, 0} =
    System.cmd("git", ["show", "#{ref}:packages/orbital_replanning_evidence/#{path}"])

  [_, name] = Regex.run(~r/defmodule ([\w.]+) do/, old_src)
  old_src = String.replace(old_src, "defmodule #{name} do", "defmodule Old.#{name} do")
  Code.compiler_options(ignore_module_conflict: true)
  [{old, _}] = Code.compile_string(old_src)
  new = Module.concat([name])
  src = File.read!(path) <> old_src
  keys = Regex.scan(~r/"([a-z_0-9]+)"/, src) |> Enum.map(&Enum.at(&1, 1)) |> Enum.uniq()

  lits = [
    "id_1",
    "id_2",
    "x",
    "stale",
    "unknown",
    "rejected",
    "review_candidate_rejection",
    "review_provider_counteroffer",
    "blocked",
    "review_required",
    "passed"
  ]

  lits =
    lits ++ (Regex.scan(~r/"([a-z_0-9]{3,60})"/, src) |> Enum.map(&Enum.at(&1, 1)) |> Enum.uniq())

  nested = fn nested ->
    for k <- Enum.take_random(keys, 6),
        into: %{},
        do:
          {k, Enum.random([nil, 0, 1.5, 3, "x", "id_3", Enum.random(lits)])}
          |> then(fn m ->
            if nested > 0 and :rand.uniform() < 0.5,
              do: Map.put(m, "throughput_model", %{Enum.random(keys) => 2.5}),
              else: m
          end)
  end

  vals = fn ->
    case :rand.uniform(9) do
      1 ->
        nil

      2 ->
        ""

      3 ->
        0

      4 ->
        1.5

      5 ->
        true

      6 ->
        if :rand.uniform() < 0.5,
          do: nested.(0),
          else: %{
            "candidate_id" => "id_9",
            "scenario_id" => "s",
            "provider_counteroffer_id" => "id_8"
          }

      _ ->
        Enum.random(lits)
    end
  end

  safe = fn m, f, a ->
    try do
      apply(m, f, a)
    rescue
      e -> {:raised, e.__struct__}
    end
  end

  mism =
    for i <- 1..4000, reduce: 0 do
      acc ->
        row = for k <- keys, :rand.uniform() < 0.5, into: %{}, do: {k, vals.()}

        row =
          if :rand.uniform() < 0.8,
            do:
              Map.merge(row, %{
                "metric" => Enum.random(lits),
                "status" => "violated",
                "value" => Enum.random([nil, 1.5, 2])
              }),
            else: row

        row =
          Map.merge(row, %{
            "reviewable" => :rand.uniform() < 0.9,
            "rejection_status" => "rejected",
            "required_operator_action" =>
              Enum.random(["review_candidate_rejection", "review_provider_counteroffer"]),
            "dropped_candidate_count" => Enum.random([0, 2]),
            "input_candidate_count" => 5
          })

        row = if :rand.uniform() < 0.8, do: Map.put(row, "id", "id_#{i}"), else: row

        a =
          for {f, args} <- [
                {:pressure_event, [row, "p"]},
                {:pressure_branch, [row, "p", i]},
                {:events, [row, "p"]}
              ],
              function_exported?(new, f, length(args)),
              do: {safe.(old, f, args), safe.(new, f, args)}

        acc + Enum.count(a, fn {x, y} -> x != y end)
    end

  nonempty =
    for i <- 1..2000, reduce: 0 do
      acc ->
        row = for k <- keys, :rand.uniform() < 0.5, into: %{}, do: {k, vals.()}

        row =
          Map.merge(row, %{
            "reviewable" => true,
            "rejection_status" => "rejected",
            "required_operator_action" =>
              Enum.random(["review_candidate_rejection", "review_provider_counteroffer"]),
            "id" => "id_#{i}"
          })

        if safe.(
             new,
             if(function_exported?(new, :pressure_event, 2), do: :pressure_event, else: :events),
             [row, "p"]
           ) not in [nil, [], nil, {:raised, ArgumentError}, {:raised, FunctionClauseError}],
           do: acc + 1,
           else: acc
    end

  IO.puts("#{base}: mismatches #{mism}; non-empty events #{nonempty}/2000")
end
