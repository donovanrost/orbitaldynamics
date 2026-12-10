defmodule Orbital.Link.DownlinkLinkBudgetTest do
  use ExUnit.Case, async: true

  alias Orbital.Link.DownlinkLinkBudget

  defp contact do
    %{
      id: "dl_1",
      type: "downlink",
      spacecraft_id: "sc_1",
      ground_station_id: "gs_1",
      direction: "downlink",
      mode: "fixed_single_carrier",
      starts_at_s: 100.0,
      ends_at_s: 220.0,
      source_window_id: "access_1",
      source_window_revision: "window-r7"
    }
  end

  defp params(overrides \\ %{}) do
    Map.merge(
      %{
        source: "mission_rf_configuration",
        source_revision: "rf-config-r4",
        access_window: %{
          id: "access_1",
          revision: "window-r7",
          spacecraft_id: "sc_1",
          ground_station_id: "gs_1",
          starts_at_s: 90.0,
          ends_at_s: 230.0,
          source: "access_windows.v1",
          source_revision: "trajectory-r12"
        },
        geometry: %{
          slant_range: %{value: 1_000.0, unit: "km"},
          elevation: %{value: 30.0, unit: "deg"},
          sample_at: %{value: 160.0, unit: "s"}
        },
        spacecraft_terminal: %{
          id: "sc_terminal_1",
          spacecraft_id: "sc_1",
          source: "spacecraft_terminal_catalog",
          revision: "sc-terminal-r3",
          direction: "downlink",
          mode: "fixed_single_carrier",
          carrier_frequency: %{value: 2.2e9, unit: "Hz"},
          transmit_power: %{value: 20.0, unit: "W"},
          transmit_antenna_gain: %{value: 5.0, unit: "dBi"}
        },
        ground_terminal: %{
          id: "gs_terminal_1",
          ground_station_id: "gs_1",
          source: "ground_terminal_catalog",
          revision: "gs-terminal-r9",
          direction: "downlink",
          mode: "fixed_single_carrier",
          carrier_frequency: %{value: 2.2e9, unit: "Hz"},
          receive_antenna_gain: %{value: 35.0, unit: "dBi"},
          system_noise_temperature: %{value: 500.0, unit: "K"}
        },
        rf_link: %{
          direction: "downlink",
          mode: "fixed_single_carrier",
          carrier_frequency: %{value: 2.2e9, unit: "Hz"},
          occupied_bandwidth: %{value: 1.0e6, unit: "Hz"},
          explicit_losses: %{value: 3.0, unit: "dB"},
          coding_efficiency: %{value: 0.5, unit: "ratio"},
          modulation_efficiency: %{value: 1.0, unit: "bit/s/Hz"}
        },
        margin_policy: %{
          minimum_elevation: %{value: 10.0, unit: "deg"},
          required_eb_n0: %{value: 3.0, unit: "dB"},
          required_margin: %{value: 2.0, unit: "dB"}
        }
      },
      overrides
    )
  end

  defp transmission_params do
    legacy = params()

    mode = %{
      id: "test_mode",
      source: "Synthetic radio, revision A, table 1",
      net_bits_per_symbol: 0.5,
      roll_off: 0,
      symbol_rates_sps: [1_000_000],
      implementation_loss_db: 0,
      modulation_loss_db: 0,
      threshold: %{
        basis: "eb_n0",
        value_db: 3,
        reference_bits_per_symbol: 0.5,
        target: %{metric: "ber", probability: 1.0e-5}
      }
    }

    rf =
      legacy.rf_link
      |> Map.drop([:occupied_bandwidth, :coding_efficiency, :modulation_efficiency])
      |> Map.merge(%{transmission: mode, allocated_bandwidth: legacy.rf_link.occupied_bandwidth})

    %{legacy | rf_link: rf, margin_policy: Map.delete(legacy.margin_policy, :required_eb_n0)}
  end

  test "equivalent sourced and historical declarations give the same closure and delivered rate" do
    for loss <- [3.0, 150.0] do
      build = fn p ->
        DownlinkLinkBudget.build(contact(), put_in(p, [:rf_link, :explicit_losses, :value], loss))
      end

      old = build.(params())
      new = build.(transmission_params())
      assert new["status"] == old["status"]

      assert new["derived"]["supported_data_rate_bps"] ==
               old["derived"]["supported_data_rate_bps"]

      assert_in_delta new["derived"]["eb_n0_db"], old["derived"]["eb_n0_db"], 1.0e-12
      assert :ok = DownlinkLinkBudget.validate_artifact(new)

      assert new ==
               DownlinkLinkBudget.evidence_for_contact(
                 Map.put(contact(), :downlink_link_budget, new)
               )

      for field <- Map.keys(new["derived"]) -- Map.keys(old["derived"]) do
        modified = put_in(new, ["derived", field], "changed")

        revised =
          Map.put(modified, "id", DownlinkLinkBudget.artifact_id(Map.delete(modified, "id")))

        assert {:error, _} = DownlinkLinkBudget.validate_artifact(revised)
      end

      for field <- Map.keys(new["rf_link"]["transmission"]) do
        assert {:error, _} =
                 DownlinkLinkBudget.validate_artifact(
                   put_in(new, ["rf_link", "transmission", field], nil)
                 )
      end
    end
  end

  test "rate closure, RF shortfall and geometry precedence include both losses" do
    p =
      transmission_params()
      |> put_in([:rf_link, :transmission, :symbol_rates_sps], [1000, 10000, 100_000])
      |> put_in([:rf_link, :transmission, :implementation_loss_db], 1.5)
      |> put_in([:rf_link, :transmission, :modulation_loss_db], 0.5)

    cn0 = DownlinkLinkBudget.build(contact(), p)["derived"]["c_n0_db_hz"]
    p = put_in(p, [:rf_link, :explicit_losses, :value], 3 + cn0 - 47)
    b = DownlinkLinkBudget.build(contact(), p)
    d = b["derived"]
    assert d["evaluated_symbol_rate_sps"] == 10000
    assert d["supported_data_rate_bps"] == 5000
    assert_in_delta d["received_es_n0_db"], 7, 1.0e-12
    assert_in_delta d["effective_es_n0_db"], 5, 1.0e-12
    assert_in_delta d["eb_n0_db"], 47 - 10 * :math.log10(5000), 1.0e-12
    p = put_in(p, [:rf_link, :explicit_losses, :value], 150)
    b = DownlinkLinkBudget.build(contact(), p)
    assert b["status"] == "insufficient_link_margin"
    assert b["derived"]["evaluated_symbol_rate_sps"] == 1000
    assert b["derived"]["supported_volume_mb"] == 0
    assert b["derived"]["pass_fail_margin_db"] < 0

    assert DownlinkLinkBudget.build(contact(), put_in(p, [:geometry, :elevation, :value], 1))[
             "status"
           ] == "below_minimum_elevation"
  end

  test "declared clock order has one identity with atmospheric evidence" do
    p =
      transmission_params()
      |> put_in([:rf_link, :atmosphere], Map.put(atmosphere(), "other_losses_db", 3.0))
      |> update_in([:rf_link], &Map.delete(&1, :explicit_losses))
      |> put_in([:rf_link, :transmission, :symbol_rates_sps], [10000, 1000])

    budget = DownlinkLinkBudget.build(contact(), p)

    assert budget ==
             DownlinkLinkBudget.build(
               contact(),
               put_in(p, [:rf_link, :transmission, :symbol_rates_sps], [1000, 10000])
             )

    assert :ok = DownlinkLinkBudget.validate_artifact(budget)
    assert [] = DownlinkLinkBudget.Spec.issues(budget, "$")
  end

  test "mixed rate declarations are rejected before building evidence" do
    p = transmission_params()

    for field <- [:coding_efficiency, :occupied_bandwidth, :modulation_efficiency] do
      assert_raise ArgumentError, ~r/incompatible/, fn ->
        DownlinkLinkBudget.build(contact(), put_in(p, [:rf_link, field], params().rf_link[field]))
      end
    end

    assert_raise ArgumentError, ~r/incompatible/, fn ->
      DownlinkLinkBudget.build(
        contact(),
        put_in(p, [:margin_policy, :required_eb_n0], %{value: 3, unit: "dB"})
      )
    end
  end

  # Synthetic S-band sample with explicit omission of out-of-range scintillation.
  defp atmosphere do
    Map.merge(
      %{
        "frequency_ghz" => 2.2,
        "elevation_deg" => 30.0,
        "exceedance_percent" => 1.0,
        "gas_route" => "at_probability",
        "editions" => Orbital.Link.Atmosphere.editions(),
        "site_ref" => "itu.site@sha256:" <> String.duplicate("1", 64),
        "coefficients_ref" => "p676.coefficients@sha256:" <> String.duplicate("2", 64),
        "rain_branch" => "rain",
        "scintillation_status" => "omitted_below_model_range",
        "oxygen_db" => 0.02,
        "vapour_db" => 0.01,
        "cloud_db" => 0.05,
        "rain_db" => 0.2,
        "tmr_k" => 275.0,
        "tmr_source" => "default_275_k",
        "other_losses_db" => 3.0
      },
      Orbital.Link.Atmosphere.totals(0.02, 0.01, 0.05, 0.2, 0, 275.0)
    )
  end

  test "build and replay bind atmospheric loss and derive the requested noise exactly once" do
    for mode <- [:caller, :coupled] do
      {e, ground} =
        case mode do
          :caller ->
            {atmosphere(), params().ground_terminal}

          :coupled ->
            {Map.merge(atmosphere(), %{"noise_excluding_sky_k" => 140, "sky_coupling" => 0.75}),
             Map.delete(params().ground_terminal, :system_noise_temperature)}
        end

      rf = params().rf_link |> Map.delete(:explicit_losses) |> Map.put(:atmosphere, e)
      input = params(%{rf_link: rf, ground_terminal: ground})
      budget = DownlinkLinkBudget.build(contact(), input)
      assert :ok == DownlinkLinkBudget.validate_artifact(budget)
      assert [] == DownlinkLinkBudget.Spec.issues(budget)
      assert budget["rf_link"]["explicit_losses"]["value"] == 3 + e["total_db"]
      assert "scintillation_omitted_below_4_ghz" in budget["model_limits"]
      expected_t = if mode == :caller, do: 500, else: 140 + 0.75 * e["sky_temperature_k"]
      assert budget["ground_terminal"]["system_noise_temperature"]["value"] == expected_t

      for {field, value} <- [
            {"elevation_deg", 45},
            {"frequency_ghz", 2.3},
            {"rain_db", 0.4},
            {"total_db", 0},
            {"site_ref", "itu.site@sha256:" <> String.duplicate("4", 64)},
            {"sky_temperature_k", 50}
          ] do
        assert {:error, _} =
                 DownlinkLinkBudget.validate_artifact(
                   put_in(budget, ["rf_link", "atmosphere", field], value)
                 )
      end

      assert_raise ArgumentError, fn ->
        DownlinkLinkBudget.build(
          contact(),
          put_in(input, [:rf_link, :atmosphere, "elevation_deg"], 10)
        )
      end

      assert_raise ArgumentError, fn ->
        DownlinkLinkBudget.build(
          contact(),
          put_in(input, [:rf_link, :explicit_losses], %{value: 3, unit: "dB"})
        )
      end

      if mode == :coupled do
        assert_raise ArgumentError, fn ->
          DownlinkLinkBudget.build(
            contact(),
            Map.put(input, :ground_terminal, params().ground_terminal)
          )
        end
      end
    end
  end

  defp atmospheric_profile do
    alias Orbital.Link.Atmosphere
    alias Atmosphere.{Site, Coefficients}
    grid = Enum.map(2..700, &(&1 / 2))
    rows = fn fs -> Enum.map_join(fs, "\n", &"#{&1} 0.01 0 0 0") end

    {:ok, tables} =
      Coefficients.parse(rows.(Enum.sort([118.75 | grid])), rows.(grid), "synthetic")

    site_file = Application.app_dir(:orbital_link, "priv/examples/atmosphere/synthetic_site.json")
    {:ok, site} = Site.parse(File.read!(site_file))

    link = %{
      frequency_ghz: 8.2,
      polarization: :circular,
      antenna_diameter_m: 1,
      antenna_efficiency: 0.65
    }

    {:ok, profile} = Atmosphere.prepare(site, link, 1, tables)
    profile
  end

  test "fractional GHz carrier binds to an exact Hz carrier through the public workflow" do
    alias Orbital.Link.Atmosphere
    profile = atmospheric_profile()
    {:ok, result} = Atmosphere.evaluate(profile, 30)

    input =
      Enum.reduce([:ground_terminal, :spacecraft_terminal, :rf_link], params(), fn k, acc ->
        put_in(acc, [k, :carrier_frequency, :value], 8.2e9)
      end)

    rf =
      input.rf_link
      |> Map.delete(:explicit_losses)
      |> Map.put(:atmosphere, Map.put(result, "other_losses_db", 3))

    budget = DownlinkLinkBudget.build(contact(), Map.put(input, :rf_link, rf))
    assert :ok = DownlinkLinkBudget.validate_artifact(budget)
    assert budget["rf_link"]["explicit_losses"]["value"] == 3 + result["total_db"]

    for key <- ["site_ref", "coefficients_ref"] do
      core =
        budget
        |> Map.delete("id")
        |> put_in(
          ["rf_link", "atmosphere", key],
          "unrelated@sha256:" <> String.duplicate("4", 64)
        )

      assert {:error, message} =
               DownlinkLinkBudget.validate_artifact(
                 Map.put(core, "id", DownlinkLinkBudget.artifact_id(core))
               )

      assert message =~ "dataset reference"
    end
  end

  test "sky-coupled pass reproduces the atmospheric point budget and loses low-elevation playback" do
    alias Orbital.Link.{Antenna, Atmosphere, PassCapacity, PassExample}
    profile = atmospheric_profile()
    {:ok, sky} = Atmosphere.evaluate(profile, 30)

    point =
      Enum.reduce([:ground_terminal, :spacecraft_terminal, :rf_link], params(), fn k, acc ->
        put_in(acc, [k, :carrier_frequency, :value], 8.2e9)
      end)

    point = update_in(point.ground_terminal, &Map.delete(&1, :system_noise_temperature))

    point =
      update_in(point.rf_link, fn rf ->
        rf
        |> Map.delete(:explicit_losses)
        |> Map.put(
          :atmosphere,
          Map.merge(sky, %{
            "other_losses_db" => 3,
            "noise_excluding_sky_k" => 140,
            "sky_coupling" => 0.75
          })
        )
      end)

    budget = DownlinkLinkBudget.build(contact(), point)

    d =
      %{
        PassExample.declaration()
        | transmit_power_w: 20,
          frequency_hz: 8.2e9,
          line_loss_db: 3,
          noise: {:sky, 140, 0.75}
      }
      |> Map.put(:atmosphere, profile)
      |> put_in([:spacecraft, :pattern], Antenna.isotropic(5))
      |> put_in([:ground, :pattern], Antenna.isotropic(35))

    policy = PassExample.policy()
    p = PassCapacity.prepare(d, policy)
    assert {:ok, cn0} = PassCapacity.sample(p, PassExample.geometry(1000, 30))
    assert_in_delta cn0, budget["derived"]["c_n0_db_hz"], 1.0e-12

    # Set a single 1 Msps clock to close at precisely 30 degrees.
    d =
      d
      |> put_in([:mode, "symbol_rates_sps"], [1.0e6])
      |> put_in([:mode, "threshold", "value_db"], cn0 - 60.0 - policy["required_margin_db"])

    geometry = fn t -> PassExample.geometry(1000, 5 + 50 * (t - 100) / 120) end

    build = fn declaration ->
      PassCapacity.build(
        contact(),
        PassCapacity.prepare(declaration, policy),
        geometry,
        PassExample.source(),
        PassExample.controls()
      )
    end

    atmospheric = build.(d)
    clear = build.(Map.delete(%{d | noise: {:fixed, 140}}, :atmosphere))
    assert [wet_segment] = atmospheric["segments"]
    assert [clear_segment] = clear["segments"]
    assert clear_segment["starts_at_s"] == 102
    assert_in_delta wet_segment["starts_at_s"], 162, 0.0011
    assert_in_delta clear["supported_bits"] - atmospheric["supported_bits"], 60.0e6, 1100
    assert :ok == PassCapacity.validate_artifact(atmospheric)
  end

  test "builds a passing, self-validating budget with a derived data volume" do
    budget = DownlinkLinkBudget.build(contact(), params())

    assert budget["schema_contract"] == DownlinkLinkBudget.schema_contract()
    assert budget["status"] == "supported"
    assert budget["pass"] == true
    assert "downlink_link_budget:" <> _digest = budget["id"]
    assert DownlinkLinkBudget.validate_artifact(budget) == :ok

    # 1 MHz bandwidth * 0.5 coding * 1 bit/s/Hz = 500 kbit/s over the 120 s contact.
    assert budget["derived"]["supported_data_rate_bps"] == 500_000.0
    assert budget["derived"]["supported_volume_mb"] == 7.5
  end

  test "building is deterministic" do
    assert DownlinkLinkBudget.build(contact(), params()) ==
             DownlinkLinkBudget.build(contact(), params())
  end

  test "a margin failure yields zero supported rate rather than an error" do
    weak =
      params(%{
        margin_policy: %{
          minimum_elevation: %{value: 10.0, unit: "deg"},
          required_eb_n0: %{value: 90.0, unit: "dB"},
          required_margin: %{value: 2.0, unit: "dB"}
        }
      })

    budget = DownlinkLinkBudget.build(contact(), weak)

    assert budget["pass"] == false
    assert budget["derived"]["supported_data_rate_bps"] == 0.0
    assert DownlinkLinkBudget.validate_artifact(budget) == :ok
  end

  test "evidence attached to a contact is returned and exposes volume and rate" do
    budget = DownlinkLinkBudget.build(contact(), params())
    attached = Map.put(contact(), :downlink_link_budget, budget)

    assert DownlinkLinkBudget.evidence_for_contact(attached) == budget
    assert DownlinkLinkBudget.supported_volume_mb(attached) == 7.5
    assert DownlinkLinkBudget.supported_data_rate_bps(attached) == 500_000.0
    assert DownlinkLinkBudget.evidence_for_contact(contact()) == nil
  end

  test "evidence bound to a different contact window is rejected as stale" do
    budget = DownlinkLinkBudget.build(contact(), params())

    stale =
      contact()
      |> Map.put(:source_window_revision, "window-r8")
      |> Map.put(:downlink_link_budget, budget)

    assert_raise ArgumentError, fn -> DownlinkLinkBudget.evidence_for_contact(stale) end
  end

  test "tampered artifacts fail validation" do
    budget = DownlinkLinkBudget.build(contact(), params())

    assert {:error, _reason} =
             DownlinkLinkBudget.validate_artifact(Map.put(budget, "model", "other"))

    assert {:error, _reason} = DownlinkLinkBudget.validate_artifact(Map.delete(budget, "derived"))
    assert {:error, "artifact must be a map"} = DownlinkLinkBudget.validate_artifact(:nope)
  end

  test "out-of-envelope inputs and missing parameters raise" do
    far = put_in(params(), [:geometry, :slant_range], %{value: 50_000.0, unit: "km"})
    assert_raise ArgumentError, fn -> DownlinkLinkBudget.build(contact(), far) end

    assert_raise ArgumentError, fn ->
      DownlinkLinkBudget.build(contact(), Map.delete(params(), :rf_link))
    end

    assert_raise ArgumentError, fn -> DownlinkLinkBudget.build(:not_a_map, params()) end
  end

  test "capabilities declare the contract and the catalogue registers the package" do
    assert %{artifact_contract: "downlink_link_budget.v1"} = DownlinkLinkBudget.capabilities()

    assert Orbital.Link.ArtifactCatalog in Application.fetch_env!(
             :orbital_link,
             :artifact_catalogs
           )
  end
end
