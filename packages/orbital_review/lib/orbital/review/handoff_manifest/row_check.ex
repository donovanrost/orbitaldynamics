defmodule Orbital.Review.HandoffManifest.RowCheck do
  @moduledoc """
  Extension point for the row checks of `scheduler_handoff_manifest.v2`.

  The manifest spec lives here and validates the manifest, its counts, its authority boundary and
  the boundary of every row. Checks of row content that need packages above this one (the
  source-report and timeline row contracts) are contributed by those packages: each lists a
  module implementing this behaviour under the `:handoff_row_checks` key of its application
  environment, the same way packages register artifact catalogues. Without such a package loaded
  a row is checked for its authority boundary and its declared shape only.
  """

  @env_key :handoff_row_checks

  @doc "Appends the issues found in one manifest row to `issues`."
  @callback validate_row(issues :: list(), path :: String.t(), row :: map()) :: list()

  @doc "Row-check modules registered by every loaded application, in application-name order."
  @spec registered() :: [module()]
  def registered do
    Application.loaded_applications()
    |> Enum.map(&elem(&1, 0))
    |> Enum.sort()
    |> Enum.flat_map(&Application.get_env(&1, @env_key, []))
    |> Enum.uniq()
    |> Enum.filter(&Code.ensure_loaded?/1)
  end
end
