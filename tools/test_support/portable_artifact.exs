defmodule PortableArtifact do
  @moduledoc false
  import ExUnit.Assertions

  def assert_portable(term) do
    {:ok, host} = :inet.gethostname()

    roots = [
      File.cwd!(),
      Path.expand("../.."),
      Mix.Project.build_path(),
      System.user_home!(),
      System.tmp_dir!(),
      to_string(:code.root_dir()),
      "portable-bundle-"
    ]

    names = [System.get_env("USER"), to_string(host)] |> Enum.reject(&(&1 in [nil, ""]))
    segments = for name <- names, sep <- ["/", "\\"], do: sep <> name <> sep
    check(term, :binary.compile_pattern(roots ++ segments ++ ["@" <> to_string(host)]))
  end

  defp check(map, pattern) when is_map(map) do
    for {k, v} <- Map.to_list(map) do
      check(k, pattern)
      check(v, pattern)
    end

    :ok
  end

  defp check(list, pattern) when is_list(list), do: Enum.each(list, &check(&1, pattern))
  defp check(tuple, pattern) when is_tuple(tuple), do: check(Tuple.to_list(tuple), pattern)
  defp check(atom, pattern) when is_atom(atom), do: check(Atom.to_string(atom), pattern)

  defp check(text, pattern) when is_binary(text) do
    assert :binary.match(text, pattern) == :nomatch, "local source in #{inspect(text)}"

    refute String.printable?(text) and
             Regex.match?(~r"\A(?:/[^/\s]|[a-zA-Z]:[\\/]|[\\/]{2}[^/\s])", text),
           "absolute path in #{inspect(text)}"
  end

  defp check(_, _), do: :ok
end
