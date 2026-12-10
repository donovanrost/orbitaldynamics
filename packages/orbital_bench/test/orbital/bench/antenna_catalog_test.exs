defmodule Orbital.Bench.AntennaCatalogTest do
  use ExUnit.Case, async: true
  alias Orbital.Components
  alias Orbital.Components.{Catalog, Fidelity}
  alias Orbital.Link.{Antenna, Polarization, DownlinkLinkBudget}
  alias Orbital.Link.Antenna.{Component, Table}
  alias Orbital.Link.DownlinkLinkBudget.AntennaTerms
  alias Orbital.Campaign.Validation.Level5ContractFixtures

  test "source-pinned patterns feed a validated point budget at their respective frequencies" do
    dir = Application.app_dir(:orbital_link, "priv/examples/antenna_catalog")

    files =
      Map.new(Path.wildcard(Path.join(dir, "*/*")), fn path ->
        {Path.relative_to(path, dir), File.read!(path)}
      end)

    assert {:ok, layer} =
             Catalog.layer(files, %{
               "id" => "antenna",
               "namespaces" => ["antenna"],
               "distribution" => "public"
             })

    assert {:ok, catalog} = Catalog.compose([Catalog.builtin(), layer])
    assert {:ok, only_antennas} = Catalog.compose([layer])
    assert {:ok, _report} = Fidelity.catalog(only_antennas, Component.fidelity_declarations())
    baseline = Level5ContractFixtures.downlink_link_budget_fixture()

    for name <- ["patch", "dish"] do
      record = Catalog.record(catalog, "antenna." <> name, "1")
      binding = Catalog.binding(catalog, "antenna." <> name <> "_binding", "1")
      assert {:ok, params} = Components.resolve(binding, record)
      p = Component.pattern(binding["model"]["variant"], params)
      direction = {1, 0, 0}
      sample = Antenna.gain_dbi(p, direction)
      assert sample < 0
      reference = {Antenna.isotropic(3), {0, 0, 1}}

      {tx, rx} =
        if name == "patch", do: {{p, direction}, reference}, else: {reference, {p, direction}}

      facts = record["facts"]

      plf =
        if name == "patch",
          do: Polarization.plf(Polarization.state(:rhcp, facts["axial_ratio"]["value"]), 1, 0),
          else: 1

      assert {:error, :no_link} = AntennaTerms.fold(tx, rx, 0)
      assert {:ok, terms} = AntennaTerms.fold(tx, rx, plf, 1.5)
      frequency = facts["frequency_hz"]["value"] || facts["frequency_hz"]["typ"]

      inputs =
        baseline
        |> Map.take(
          ~w(spacecraft_terminal ground_terminal rf_link access_window geometry margin_policy)
        )
        |> Map.merge(Map.take(baseline["provenance"], ~w(source source_revision)))
        |> put_in(
          ["spacecraft_terminal", "transmit_antenna_gain", "value"],
          terms.transmit_gain_dbi
        )
        |> put_in(["ground_terminal", "receive_antenna_gain", "value"], terms.receive_gain_dbi)
        |> put_in(["rf_link", "explicit_losses", "value"], terms.explicit_losses_db)

      inputs =
        Enum.reduce(~w(spacecraft_terminal ground_terminal rf_link), inputs, fn section, acc ->
          put_in(acc, [section, "carrier_frequency", "value"], frequency)
        end)

      inputs =
        if name == "dish" do
          noise = facts["system_temperature"]
          assert noise["conditions"]["frequency"]["value"] == frequency

          inputs
          |> put_in(["geometry", "elevation", "value"], noise["conditions"]["elevation"]["value"])
          |> put_in(["ground_terminal", "system_noise_temperature", "value"], noise["value"])
        else
          inputs
        end

      budget = DownlinkLinkBudget.build(baseline["contact_binding"], inputs)
      assert :ok = DownlinkLinkBudget.validate_artifact(budget)
      power = 10 * :math.log10(inputs["spacecraft_terminal"]["transmit_power"]["value"])

      assert_in_delta budget["derived"]["received_power_dbw"],
                      power + sample + 3 - budget["derived"]["free_space_path_loss_db"] -
                        Polarization.loss_db(plf) - 1.5,
                      1.0e-10
    end

    assert {:ok, table} = Table.from_csv(files["documents/patch_cut.csv"])

    assert table.sha256 ==
             Catalog.record(catalog, "antenna.patch", "1")["documents"]["patch_cut"]["sha256"]
  end
end
