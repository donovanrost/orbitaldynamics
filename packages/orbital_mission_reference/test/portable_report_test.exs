defmodule Orbital.MissionReference.PortableReportTest do
  # The code server resolves each application root for the entire VM.
  use ExUnit.Case, async: false
  alias Orbital.Astro.Environment.SourceBoundProvider, as: Provider
  alias Orbital.MissionAnalysis.Support.ReplayCache
  alias Orbital.MissionReference.{Attitude.Reference, ConstellationScaling}

  @tag :tmp_dir
  test "a full planning report follows the verified table across application roots", %{
    tmp_dir: tmp
  } do
    original = Application.app_dir(:orbital_astro)
    table = Provider.checked_in_options()[:path]
    assert Path.dirname(table) == Path.join(original, "priv/environment")

    hashes =
      for name <- ["portable-bundle-a", "portable-bundle-b"] do
        root = Path.join([tmp, name, "orbital_astro"])
        copy = Path.join(root, Path.relative_to(table, original))
        File.mkdir_p!(Path.dirname(copy))
        File.cp!(table, copy)
        ebin = Path.join(root, "ebin")
        File.cp_r!(Path.join(original, "ebin"), ebin)

        opts = Keyword.put(Provider.checked_in_options(), :path, copy)
        assert {:error, _} = Provider.trusted_configuration(opts)
        assert {:ok, dataset} = Provider.load(opts)
        assert {:ok, %{dataset: ^dataset}} = Provider.trusted_configuration(dataset: dataset)

        try do
          true = :code.replace_path(:orbital_astro, String.to_charlist(ebin))
          assert Provider.checked_in_options()[:path] == copy
          {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 1, 3)
          report = Reference.run!(mission, study, include_samples: false)
          rules = report["attitude_planning"]["path_constraints"]["captured_rules"]

          assert IO.iodata_to_binary(:json.encode(rules)) =~
                   dataset.content_verification["verification_id"]

          PortableArtifact.assert_portable({mission, study, report})
          ReplayCache.digest(report)
        after
          true =
            :code.replace_path(:orbital_astro, String.to_charlist(Path.join(original, "ebin")))
        end
      end

    assert [hash, hash] = hashes
    File.write!(Path.join(tmp, "tampered"), File.read!(table) <> "\n")

    assert {:error, {:input_content_verification_failed, %{"reason" => "sha256_mismatch"}}} =
             Provider.load(
               Keyword.put(Provider.checked_in_options(), :path, Path.join(tmp, "tampered"))
             )
  end

  test "mixed fleet inputs and evidence use portable identities" do
    {mission, study} = ConstellationScaling.fleet_inputs!("mixed", 1, 3)
    report = Reference.run!(mission, study, include_samples: false)
    PortableArtifact.assert_portable({mission, study, report})
  end
end
