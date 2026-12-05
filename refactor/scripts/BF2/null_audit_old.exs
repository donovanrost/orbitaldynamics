# BUG-INT-4 audit, step 2 (run in the OLD tree: `git archive 5670afaa9^`, MIX_ENV=test).
#
#   cd packages/orbital_dynamics
#   MIX_ENV=test mix run ../../refactor/scripts/BF2/null_audit_old.exs corpus.json old.json
#
# Validates each null mutation with the pre-spec validators (`OrbitalDynamics.Contracts.validate/2`).
[corpus, out] = System.argv()

rows =
  corpus
  |> File.read!()
  |> JSON.decode!()
  |> Enum.map(fn row ->
    {_status, report} =
      try do
        OrbitalDynamics.Contracts.validate(row["artifact"], contract: row["contract"])
      rescue
        e -> {:error, %{"errors" => [%{"severity" => "error", "path" => "$", "message" => "crash: " <> Exception.message(e)}]}}
      end

    issues = for %{"severity" => "error"} = i <- report["errors"], do: [i["path"], i["message"]]
    %{"contract" => row["contract"], "label" => row["label"], "old_accept" => issues == [], "old_issues" => issues}
  end)

File.write!(out, JSON.encode!(rows))
IO.puts("#{length(rows)} rows -> #{out}")
