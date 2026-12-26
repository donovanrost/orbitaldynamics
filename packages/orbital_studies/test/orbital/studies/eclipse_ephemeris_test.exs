defmodule Orbital.Studies.EclipseEphemerisTest do
  use ExUnit.Case, async: true
  alias Orbital.Studies.{Manifest, Runner, ResultArtifact}

  @kernel Path.expand(
            "../../../../orbital_astro/test/fixtures/ephemeris/de440s-excerpt.bsp",
            __DIR__
          )

  test "a manifest binds the SPK and archives a lunar totality independently of the direction product" do
    input = %{
      "schema_version" => 1,
      "study_id" => "solar_eclipse",
      "outputs" => ["eclipses"],
      "propagator_opts" => %{"max_step_s" => 5.0},
      "scenarios" => [
        %{
          "id" => "leo",
          "spacecraft" => %{"id" => "observer", "dry_mass_kg" => 100},
          "duration_s" => 2400,
          "output_step_s" => 5,
          "initial_state" => %{
            "epoch" =>
              Orbital.Foundation.Epoch.to_map(Orbital.Foundation.Epoch.new!(839_826_997, :tai)),
            "position_km" => [1684.0321876763066, -6426.068975116824, -2206.7335856217605],
            "velocity_km_s" => [-3.2393549059560325, -2.9574972091852647, 6.140253277191655]
          }
        }
      ]
    }

    descriptor = %{
      "path" => @kernel,
      "sha256" => Orbital.Artifact.Encoding.sha256_hex(File.read!(@kernel)),
      "bodies" => ["sun", "moon"]
    }

    for {source, expected} <- [
          {input, [:earth]},
          {Map.put(input, "eclipse_ephemeris", descriptor), [:earth, :moon]}
        ] do
      assert {:ok, m} = Manifest.from_map(source)
      assert {:ok, r} = Runner.run(m.study, m.run_opts)
      assert r.errors == []
      assert [e] = r.event_results
      assert e.source.occulters == expected
      artifact = ResultArtifact.build(r)

      assert Enum.all?(
               artifact.eclipse_intervals,
               &(&1.event_model == "finite_sun_spherical_occultation")
             )

      if :moon in expected do
        assert Enum.any?(
                 artifact.assumptions["environment_models"],
                 &(&1["id"] == "environment.solar.spk")
               )

        assert Enum.any?(
                 r.metadata.run["datasets"],
                 &(&1["role"] == "eclipse_moon" and
                     &1["dataset"]["sha256"] == descriptor["sha256"])
               )

        total =
          Enum.find(artifact.eclipse_intervals, fn w ->
            Enum.any?(w.contacts, &(&1["occulter"] == "moon" and &1["regime"] == "umbra"))
          end)

        assert_in_delta total.umbra_duration_s, 21.8276, 0.01
        assert total.any_obscuration_duration_s > 1000
      end
    end

    for spec <- [
          %{"analytic" => ["moon"]},
          %{"analytic" => ["sun", "moon"]},
          Map.merge(descriptor, %{"bodies" => ["sun"], "analytic" => ["moon"]})
        ] do
      assert {:ok, m} = Manifest.from_map(Map.put(input, "eclipse_ephemeris", spec))
      assert {:ok, r} = Runner.run(m.study, m.run_opts)
      assert r.errors == []
      assert [e] = r.event_results
      assert e.source.occulters == [:earth, :moon]
      moon = e.source.ephemerides["moon"]
      assert moon["kind"] == "analytic" and moon["de440"]["direction_max_arcsec"] > 0
      assert moon["prepared_sha256"] == m.run_opts[:eclipse_positions][:moon].identity
      assert r.metadata.run["assumptions"]["eclipse_ephemerides"]["moon"] == moon
      refute Enum.any?(r.metadata.run["datasets"], &(&1["role"] == "eclipse_moon"))
      artifact = ResultArtifact.build(r)
      assert artifact.assumptions["eclipse_ephemerides"]["moon"] == moon

      assert Enum.any?(artifact.eclipse_intervals, fn w ->
               Enum.any?(w.contacts, &(&1["occulter"] == "moon"))
             end)
    end

    for bad <- [
          %{},
          %{"analytic" => []},
          %{"analytic" => ["moon", "moon"]},
          %{"analytic" => ["earth"]},
          Map.put(descriptor, "analytic", ["sun"])
        ] do
      assert {:error, {:invalid_field, "eclipse_ephemeris"}} =
               Manifest.from_map(Map.put(input, "eclipse_ephemeris", bad))
    end

    assert {:error, {:kernel_digest_mismatch, :file}} =
             Manifest.from_map(
               Map.put(input, "eclipse_ephemeris", %{
                 descriptor
                 | "sha256" => String.duplicate("0", 64)
               })
             )
  end
end
