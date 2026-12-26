defmodule Orbital.Workspace.IdentityAudit do
  @moduledoc "Keep VM-specific encodings out of published identities."

  @sites [
    {"astro/propagators/numerical.ex", :resume, 3,
     "opaque force configuration in local continuations"},
    {"conjunction/screening/sort.ex", :spill, 1, "temporary sort runs"},
    {"mission_analysis/opportunity_partitions.ex", :spill, 1, "job-local partitions"},
    {"mission_analysis/verification_evidence.ex", :spill, 1, "temporary verification rows"},
    {"mission_analysis/support/replay_cache.ex", :cache, 1, "process-local cache hash"},
    {"mission_analysis/resource/runner.ex", :cache, 2, "prefix lookups"},
    {"mission_analysis/path/runner.ex", :cache, 1, "path lookup"},
    {"mission_analysis/scheduling/verified_route.ex", :cache, 1, "job-local proof reuse"},
    {"orbit_data/catalog/index.ex", :cache, 1, "in-memory bucket index"},
    {"studies/checkpoint.ex", :payload, 1, "safe-mode result payload with separate byte digest"}
  ]

  def check!(root), do: check!(root, @sites)

  @doc false
  def check!(root, sites) do
    expected =
      Map.new(sites, fn {file, _, count, _} ->
        [package | _] = String.split(file, "/")
        {"packages/orbital_#{package}/lib/orbital/#{file}", count}
      end)

    actual =
      for file <- Path.wildcard(Path.join(root, "{packages,apps}/*/lib/**/*.ex")),
          count =
            length(
              Regex.scan(
                ~r/\b(?:term_to_binary|term_to_iovec|phash2|term_digest|ReplayCache\.digest)\b/,
                File.read!(file)
              )
            ),
          count > 0,
          into: %{},
          do: {Path.relative_to(file, root), count}

    if actual != expected do
      changed =
        (Map.to_list(actual) -- Map.to_list(expected)) ++
          (Map.to_list(expected) -- Map.to_list(actual))

      Mix.raise("Review runtime-specific identity sites and counts: #{inspect(changed)}")
    end
  end
end
