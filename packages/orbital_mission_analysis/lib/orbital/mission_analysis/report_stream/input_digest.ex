defmodule Orbital.MissionAnalysis.ReportStream.InputDigest do
  @moduledoc false
  alias Orbital.Artifact.Encoding

  # Feed the expanded canonical object to SHA-256 one field at a time.
  # Only the four object levels leading to a binding need special traversal.
  # All keys, scalars and other subtrees use the artifact encoder unchanged.
  def study(value), do: digest(value, ["path_constraints", "assets", :asset, "activity_modes"])
  def policy(value), do: digest(value, ["assets", :asset, "activity_modes"])

  defp digest(value, path) do
    {hash, _} = update({:crypto.hash_init(:sha256), %{}}, value, path)
    hash |> :crypto.hash_final() |> Base.encode16(case: :lower)
  end

  defp update({hash, cache}, bindings, []) when is_map(bindings) do
    case cache do
      %{^bindings => json} ->
        {:crypto.hash_update(hash, json), cache}

      _ ->
        json = bindings |> Encoding.canonical_json() |> IO.iodata_to_binary()

        cache =
          if map_size(cache) < 32 and byte_size(json) <= 131_072,
            do: Map.put(cache, bindings, json),
            else: cache

        {:crypto.hash_update(hash, json), cache}
    end
  end

  defp update({hash, cache}, object, [next | path]) when is_map(object) do
    {hash, cache, _} =
      object
      |> Enum.map(fn {k, v} -> {Encoding.key_string(k), v} end)
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.reduce({:crypto.hash_update(hash, "{"), cache, []}, fn {key, value},
                                                                     {hash, cache, sep} ->
        hash = :crypto.hash_update(hash, [sep, :json.encode(key), ?:])

        {hash, cache} =
          if next == :asset or key == next do
            update({hash, cache}, value, path)
          else
            append(hash, cache, value)
          end

        {hash, cache, ?,}
      end)

    {:crypto.hash_update(hash, "}"), cache}
  end

  defp update({hash, cache}, value, _), do: append(hash, cache, value)

  defp append(hash, cache, value),
    do: {:crypto.hash_update(hash, Encoding.canonical_json(value)), cache}
end
