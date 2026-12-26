defmodule Orbital.Workspace.SchemaGate do
  @moduledoc "Checks published schema revisions independently of the generated working tree."

  @directory "packages/orbital_fixtures/schemas/"
  @manifest @directory <> "manifest.json"

  def run!(root, changes, dry_run?) do
    if Enum.any?(
         changes.files,
         &String.starts_with?(&1, [@directory, "tools/schema_conformance/"])
       ) do
      Mix.shell().info("Checking schema revisions and offline conformance")

      unless dry_run? do
        baseline = baseline!(root, changes.merge_base)
        current = root |> Path.join(@manifest) |> File.read!() |> JSON.decode!()
        check!(baseline, current)

        {_, status} =
          System.cmd(Path.join(root, "tools/schema_conformance/run"), [],
            cd: root,
            into: IO.stream(),
            stderr_to_stdout: true
          )

        if status != 0, do: Mix.raise("schema conformance failed")
      end
    end
  end

  # The first publication has no manifest in the merge base.
  defp baseline!(root, base) do
    {files, 0} = System.cmd("git", ["ls-tree", "--name-only", base, "--", @manifest], cd: root)

    if files == "" do
      %{"schemas" => %{}}
    else
      {bytes, 0} = System.cmd("git", ["show", "#{base}:#{@manifest}"], cd: root)
      JSON.decode!(bytes)
    end
  end

  def check!(%{"schemas" => before}, %{"schemas" => current}) do
    for {name, entry} <- current do
      revision = Map.fetch!(entry, "revision")
      unless is_integer(revision) and revision > 0, do: Mix.raise("invalid revision for #{name}")

      if previous = Map.get(before, name) do
        changed = Map.fetch!(previous, "sha256") != Map.fetch!(entry, "sha256")

        if revision < previous["revision"] or (changed and revision == previous["revision"]),
          do: Mix.raise("#{name} needs a higher schema revision or a new contract name")
      end
    end

    :ok
  end
end
