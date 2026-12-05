defmodule OrbitalOracle.Diff do
  @moduledoc """
  Compares two corpus directories. JSON files are decoded and compared structurally: object key
  order is irrelevant, floats compare with a relative tolerance (default 1.0e-12), everything else
  compares exactly. Other files compare byte for byte. Differences print as per-file, per-path
  lines. Paths covered by `OrbitalOracle.Volatile` are ignored.

  Options: `:tolerance`, `:max_paths` (lines shown per file), `:ignore_missing_b` (files present
  only in A are not differences; used to compare a quick run against a full baseline).
  """

  alias OrbitalOracle.Volatile

  @doc "Runs the diff; returns `{:ok, file_count}` or `{:diff, lines, differing_file_count}`."
  def run(a, b, opts \\ []) do
    ctx = %{
      tol: Keyword.get(opts, :tolerance, 1.0e-12),
      limit: Keyword.get(opts, :max_paths, 20)
    }

    files_a = files(a)
    files_b = files(b)

    {lines, count} =
      (files_a ++ files_b)
      |> Enum.uniq()
      |> Enum.sort()
      |> Enum.reduce({[], 0}, fn rel, {lines, count} ->
        case {rel in files_a, rel in files_b} do
          {true, false} ->
            if opts[:ignore_missing_b],
              do: {lines, count},
              else: {["only in A: #{rel}" | lines], count + 1}

          {false, true} ->
            {["only in B: #{rel}" | lines], count + 1}

          {true, true} ->
            compare(rel, Path.join(a, rel), Path.join(b, rel), ctx, lines, count)
        end
      end)

    if count == 0, do: {:ok, length(files_a)}, else: {:diff, Enum.reverse(lines), count}
  end

  defp files(dir) do
    dir
    |> Path.join("**/*")
    |> Path.wildcard()
    |> Enum.filter(&File.regular?/1)
    |> Enum.map(&Path.relative_to(&1, dir))
  end

  defp compare(rel, pa, pb, ctx, lines, count) do
    with false <- File.read!(pa) == File.read!(pb),
         true <- String.ends_with?(rel, ".json"),
         {:ok, ja} <- decode(pa),
         {:ok, jb} <- decode(pb) do
      case diffs(ja, jb, [], Map.put(ctx, :file, rel)) do
        [] ->
          {lines, count}

        found ->
          shown = found |> Enum.take(ctx.limit) |> Enum.map(&"    #{&1}")

          more =
            if length(found) > ctx.limit,
              do: ["    ... #{length(found) - ctx.limit} more paths"],
              else: []

          header = "changed: #{rel} (#{length(found)} paths)"
          {Enum.reverse([header | shown] ++ more) ++ lines, count + 1}
      end
    else
      true ->
        {lines, count}

      _ ->
        {["changed (bytes): #{rel}" | lines], count + 1}
    end
  end

  # Keys that vary with the checkout running the generate, wherever they appear.
  @volatile_keys ["git_revision"]

  # Absolute paths embed the generating worktree's root; compare them relative to it.
  @checkout_root ~r{/[^"]*?/(?=(?:packages|apps|tools)/)}

  defp checkout_relative(value), do: Regex.replace(@checkout_root, value, "<checkout>/")

  defp decode(path) do
    {:ok, :json.decode(File.read!(path))}
  rescue
    _ -> :error
  end

  defp diffs(a, b, path, ctx) do
    cond do
      Volatile.volatile?(ctx.file, Enum.reverse(path)) -> []
      match?([key | _] when key in @volatile_keys, path) -> []
      is_binary(a) and is_binary(b) and checkout_relative(a) == checkout_relative(b) -> []
      is_map(a) and is_map(b) -> map_diffs(a, b, path, ctx)
      is_list(a) and is_list(b) -> list_diffs(a, b, path, ctx)
      a === b or numbers_equal?(a, b, ctx.tol) -> []
      true -> ["#{fmt(path)}: #{short(a)} -> #{short(b)}"]
    end
  end

  defp map_diffs(a, b, path, ctx) do
    (Map.keys(a) ++ Map.keys(b))
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.flat_map(fn key ->
      here = [key | path]

      case {Map.fetch(a, key), Map.fetch(b, key)} do
        {{:ok, x}, {:ok, y}} ->
          diffs(x, y, here, ctx)

        {{:ok, x}, :error} ->
          one_sided(ctx, here, "removed (was #{short(x)})")

        {:error, {:ok, y}} ->
          one_sided(ctx, here, "added (#{short(y)})")
      end
    end)
  end

  defp one_sided(ctx, path, text) do
    if Volatile.volatile?(ctx.file, Enum.reverse(path)), do: [], else: ["#{fmt(path)}: #{text}"]
  end

  defp list_diffs(a, b, path, ctx) do
    common =
      a
      |> Enum.zip(b)
      |> Enum.with_index()
      |> Enum.flat_map(fn {{x, y}, i} -> diffs(x, y, [i | path], ctx) end)

    if length(a) == length(b),
      do: common,
      else: ["#{fmt(path)}: length #{length(a)} -> #{length(b)}" | common]
  end

  defp numbers_equal?(a, b, tol)
       when is_number(a) and is_number(b) and (is_float(a) or is_float(b)) do
    scale = max(abs(a), abs(b))
    scale == 0 or abs(a - b) <= tol * scale
  end

  defp numbers_equal?(_, _, _), do: false

  defp fmt([]), do: "$"
  defp fmt(path), do: "$." <> (path |> Enum.reverse() |> Enum.join("."))

  defp short(value) do
    text = inspect(value, limit: 6, printable_limit: 60)
    if String.length(text) > 80, do: String.slice(text, 0, 77) <> "...", else: text
  end
end
