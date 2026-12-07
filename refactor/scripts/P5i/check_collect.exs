old = :erlang.binary_to_term(File.read!("/private/tmp/claude-501/-Users-donovanrost--herdr-worktrees-ex-orbital-dynamics-worktree-some-more-refactoring/76f7af5e-6205-4ee0-bd86-50c360d94617/scratchpad/collect_snap.bin"))
new = Orbital.CampaignEvidence.Families.Collect.declarations()
bad = for {f, d} <- old, new[f] != d, do: f
IO.inspect(bad, label: "collect mismatches")
IO.inspect(map_size(new) == map_size(old), label: "same size")
