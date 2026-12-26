defmodule Orbital.Workspace.SchemaGate do
  @moduledoc "Checks published schema revisions independently of the generated working tree."

  @directory "packages/orbital_fixtures/schemas/"
  @manifest @directory <> "manifest.json"

  @inputs [
    @directory,
    "tools/schema_conformance/",
    "packages/orbital_fixtures/study_results/",
    "packages/orbital_fixtures/studies/",
    "packages/orbital_evidence/priv/reference_fixtures/",
    "packages/orbital_astro/test/fixtures/aida/"
  ]

  def run!(root, changes, dry_run?) do
    if Enum.any?(changes.files, &String.starts_with?(&1, @inputs)) do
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
    offenders =
      for {name, entry} <- current, invalid?(before[name], entry), do: name

    if offenders != [] do
      Mix.raise(
        "Higher schema revision or new contract name required for #{Enum.join(Enum.sort(offenders), ", ")}"
      )
    end

    :ok
  end

  defp invalid?(_, %{"revision" => revision}) when not is_integer(revision) or revision < 1,
    do: true

  defp invalid?(nil, %{"revision" => _}), do: false

  defp invalid?(previous, %{"revision" => revision, "sha256" => digest}) do
    revision < previous["revision"] or
      (revision == previous["revision"] and digest != previous["sha256"])
  end
end
