defmodule Orbital.Artifact.JsonSafety.Issue do
  @moduledoc """
  Builds the issue maps reported by bounded evidence scans.

  An issue always carries `"reason"` and `"path"`; `"detail"` and
  `"_encoding_projection_action"` appear only when present.
  """

  @doc "Builds an issue map."
  def new(reason, path, detail \\ nil, projection_action \\ nil) do
    %{"reason" => reason, "path" => path}
    |> put_present("detail", detail)
    |> put_present("_encoding_projection_action", projection_action)
  end

  @doc "Prepends an issue when `condition` is true."
  def maybe(issues, condition, reason, path, detail \\ nil, projection_action \\ nil)

  def maybe(issues, true, reason, path, detail, projection_action),
    do: [new(reason, path, detail, projection_action) | issues]

  def maybe(issues, false, _reason, _path, _detail, _projection_action), do: issues

  defp put_present(map, _key, nil), do: map
  defp put_present(map, key, value), do: Map.put(map, key, value)
end
