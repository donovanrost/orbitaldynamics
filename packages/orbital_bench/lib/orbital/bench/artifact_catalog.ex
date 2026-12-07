defmodule Orbital.Bench.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of the benchmark modules: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`. orbital_bench is dev/test only, so these contracts are available
  wherever the package is loaded (the capability catalogue reports the benchmark reporting
  capability only then).
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [Orbital.Bench.Benchmark.Study.ReportSpec]
  end

  @doc "Recognises a study benchmark report by its shape; anything else passes."
  @impl true
  def infer(
        %{"schema_version" => 1, "benchmark_options" => %{}, "results" => results} = artifact,
        opts
      )
      when is_list(results) do
    if is_nil(Keyword.get(opts, :contract) || Keyword.get(opts, :schema_contract)),
      do: {:ok, "study_benchmark.v1", artifact},
      else: :pass
  end

  def infer(_artifact, _opts), do: :pass
end
