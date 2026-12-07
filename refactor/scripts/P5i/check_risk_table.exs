old = :erlang.binary_to_term(File.read!("/private/tmp/claude-501/-Users-donovanrost--herdr-worktrees-ex-orbital-dynamics-worktree-some-more-refactoring/76f7af5e-6205-4ee0-bd86-50c360d94617/scratchpad/risk_snap.bin"))
alias Orbital.ReplanningEvidence.Families.Risk.Declarations, as: D
new = Map.new(D.table() ++ D.Timeline.table())
n = for {f, d} <- old, Map.has_key?(new, f), reduce: 0 do
  acc -> if new[f] != d, do: raise("mismatch #{f}"), else: acc + 1
end
IO.puts("risk decls identical: #{n}")
