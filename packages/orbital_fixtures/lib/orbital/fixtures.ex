defmodule Orbital.Fixtures do
  @moduledoc """
  The checked-in fixtures shared across the workspace: example study manifests (`studies/`),
  their regenerated results and the other artifact fixtures (`study_results/`) and the exported
  JSON Schemas (`schemas/`).

  The files live here, in the lowest place that owns them. Every package whose tests or tools read
  them by the historical relative path (`study_results/x.json`, `studies/x.json`,
  `schemas/x.schema.json`, relative to the package directory) has a symlink of that name in its
  root pointing at this package (`ln -s ../orbital_fixtures/study_results study_results`). The test
  of this package checks that every such link resolves here.

  Regenerating a fixture works through the link from any package, for example
  `mix orbital.studies.run --manifest studies/leo_access_demo.json --output study_results/...`
  run in `packages/orbital_dynamics`.

  Code that wants an absolute path (rather than relying on the working directory) uses `path/1`.
  """

  @root Path.expand("../..", __DIR__)

  @doc "The fixture directories, as named in a package root."
  @spec directories() :: [String.t()]
  def directories, do: ~w(schemas studies study_results)

  @doc "The package directory that holds the fixtures."
  @spec root() :: Path.t()
  def root, do: @root

  @doc "The absolute path of a fixture, e.g. `path(\"study_results/execution_report_v1.json\")`."
  @spec path(Path.t()) :: Path.t()
  def path(relative) when is_binary(relative), do: Path.join(@root, relative)
end
