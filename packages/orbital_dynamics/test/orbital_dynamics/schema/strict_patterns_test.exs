defmodule OrbitalDynamics.Schema.StrictPatternsTest do
  use ExUnit.Case, async: true

  alias Orbital.Artifact.{Catalog, Encoding}
  alias Orbital.Studies.Manifest.EarthOrientationInput
  alias Orbital.Studies.DatasetLock

  @digest String.duplicate("a", 64)

  test "the runtime agrees with the external token vectors" do
    vectors = "../../tools/schema_conformance/tokens.json" |> File.read!() |> JSON.decode!()

    for %{"pattern" => pattern, "valid" => valid, "invalid" => invalid} <- vectors do
      regex = Regex.compile!(pattern, [:dollar_endonly])
      for value <- valid, do: assert(Regex.match?(regex, value))
      for value <- invalid, do: refute(Regex.match?(regex, value))
    end
  end

  test "dataset bindings reject a final LF in either external token" do
    entry = %{"role" => "orbit", "ref" => "truth.orbit@sha256:" <> @digest, "selection" => %{}}

    fields =
      properties("result_artifact.v2")["run"]["properties"]["datasets"]["items"]["properties"]

    for key <- ~w(role ref) do
      parity(fields[key], entry[key], fn value ->
        match?({:ok, _}, DatasetLock.index([Map.put(entry, key, value)]))
      end)
    end
  end

  test "digests, UTC suffixes and prefixed identities have strict ends" do
    context =
      Orbital.Governance.AuthorityContext.new!(%{
        "schema_contract" => "authority_context.v2",
        "authority_source" => "board",
        "source_revision" => "rev-1",
        "effective_from" => "2026-01-01T00:00:00.000000Z",
        "evaluation_time" => "2026-06-01T00:00:00.000000Z",
        "valid_until" => "2027-01-01T00:00:00.000000Z"
      })

    revision = %{
      "schema_contract" => "timeline_revision.v1",
      "identity_scheme" => "sha256_canonical_json",
      "canonicalization" => "timeline_revision_content.v1",
      "prior_revision_id" => "timeline_revision.sha256:" <> @digest,
      "replacement_revision_id" => "timeline_revision.sha256:" <> String.duplicate("b", 64),
      "transition_batch_id" => "timeline_transition_batch.sha256:" <> @digest
    }

    for {artifact, keys} <- [
          {context, ~w(authority_context_id effective_from)},
          {revision, ~w(prior_revision_id transition_batch_id)}
        ],
        key <- keys do
      parity(properties(artifact["schema_contract"])[key], artifact[key], fn value ->
        match?({:ok, _}, Catalog.validate(Map.put(artifact, key, value)))
      end)
    end
  end

  test "digest fields agree with the campaign validator and manifest loader" do
    lint = File.read!("study_results/campaign_request_lint_v1.json") |> JSON.decode!()
    request = properties("campaign_request_lint.v1")["request"]["properties"]

    parity(request["sha256"], lint["request"]["sha256"], fn value ->
      match?({:ok, _}, Catalog.validate(put_in(lint, ["request", "sha256"], value)))
    end)

    base = Application.app_dir(:orbital_astro, "priv/reference_data")
    path = "finals2000A.daily"
    digest = Encoding.sha256_hex(File.read!(Path.join(base, path)))
    orientation = properties("study_manifest.v3")["earth_orientation"]["properties"]

    parity(orientation["sha256"], digest, fn value ->
      match?({:ok, _}, EarthOrientationInput.parse(%{"path" => path, "sha256" => value}, base))
    end)
  end

  defp properties("study_manifest.v3"),
    do: OrbitalDynamics.Schema.StudyManifest.json_schema()["properties"]

  defp properties(contract) do
    {:ok, schema} = OrbitalDynamics.Schema.json_schema(contract)
    schema["properties"]
  end

  defp parity(%{"type" => "string", "pattern" => pattern}, good, valid?) do
    regex = Regex.compile!(pattern, [:dollar_endonly])
    assert valid?.(good)
    assert Regex.match?(regex, good)
    refute valid?.(good <> "\n")
    refute Regex.match?(regex, good <> "\n")
  end

  test "exported and embedded schema patterns are portable" do
    for glob <- [
          "schemas/*.json",
          "../orbital_campaign/priv/schemas/*.json",
          "../*/lib/**/*.schema.json"
        ] do
      files = Path.wildcard(glob)
      assert files != [], "no schemas matched #{glob}"
      for file <- files, do: file |> File.read!() |> JSON.decode!() |> check_patterns(file)
    end
  end

  defp check_patterns(map, file) when is_map(map) do
    Enum.each(map, fn
      {"pattern", regex} when is_binary(regex) ->
        assert Orbital.Artifact.Patterns.portable?(regex),
               "non-portable pattern in #{file}: #{regex}"

      {_, value} ->
        check_patterns(value, file)
    end)
  end

  defp check_patterns(list, file) when is_list(list),
    do: Enum.each(list, &check_patterns(&1, file))

  defp check_patterns(_, _), do: :ok
end
