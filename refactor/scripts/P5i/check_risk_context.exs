old = :erlang.binary_to_term(File.read!("/private/tmp/claude-501/-Users-donovanrost--herdr-worktrees-ex-orbital-dynamics-worktree-some-more-refactoring/76f7af5e-6205-4ee0-bd86-50c360d94617/scratchpad/rc_snap.bin"))
alias Orbital.CampaignEvidence.Families.RiskContext, as: R
new = for {f, _} <- old, do: {f, %{prefix: nil}}
for {f, d} <- old do
  pairs = R.field_pairs(f)
  exp = Enum.map(d.fields, fn {n, s} -> {d.prefix <> n, s} end)
  if pairs != exp, do: raise("field mismatch #{f}")
end
IO.puts("fields ok #{length(old)}")
