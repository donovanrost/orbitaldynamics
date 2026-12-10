defmodule Orbital.Link.AtmosphereTest do
  use ExUnit.Case, async: true
  alias Orbital.Link.Atmosphere
  alias Orbital.Link.Atmosphere.{Coefficients, Gas, Rain, Site, Troposphere}

  @example Path.expand("../../../priv/examples/atmosphere/synthetic_site.json", __DIR__)
  @site File.read!(@example)
  @external_resource @example
  defp close(actual, expected),
    do: assert_in_delta(actual, expected, max(abs(expected) * 1.0e-9, 1.0e-15))

  defp grid(extra?) do
    frequencies = Enum.map(2..700, &(&1 / 2))
    frequencies = if extra?, do: Enum.sort([118.75 | frequencies]), else: frequencies
    Enum.map_join(frequencies, "\n", fn f -> "#{f} 1.0 0.0 0.0 0.0" end)
  end

  setup_all do
    one = grid(true)
    two = grid(false)
    {:ok, tables} = Coefficients.parse(one, two, "synthetic")
    {:ok, site} = Site.parse(@site)
    %{tables: tables, site: site, one: one, two: two}
  end

  defp link(f),
    do: %{
      frequency_ghz: f,
      polarization: :circular,
      antenna_diameter_m: 1,
      antenna_efficiency: 0.65
    }

  defp site(change),
    do: @site |> JSON.decode!() |> Map.merge(change) |> JSON.encode!() |> Site.parse()

  # SG3 ValEx rev 8.3.0, P.838-3 Sp.Att row 20 and P.618-14 A_Rain row 23.
  test "rain coefficients, effective path length and extrapolation" do
    {:ok, v} = Rain.prepare(14.25, 0, 51.5, 2.45273333333333 - 0.031382983999999, 26.48052, 1)
    {:ok, a} = Rain.evaluate(v, 31.076991235657)

    for {k, expected} <- [
          k: 0.0397548797329313,
          alpha: 1.12418042813791,
          slant_km: 4.69081739209847,
          ground_km: 4.01756521935821,
          specific_db_km: 1.58130839366869,
          reduction: 0.8764777984664,
          vertical: 1.04563413964194,
          effective_km: 4.29901737938415,
          a001_db: 6.79807226654774,
          beta: 0,
          loss_db: 0.495317069022985
        ] do
      close(a[k], expected)
    end

    for {h, r} <- [{0, 15}, {-1, 15}, {1, 0}] do
      {:ok, v} = Rain.prepare(10, 45, 0, h, r, 0.001)
      assert {:ok, %{loss_db: loss}} = Rain.evaluate(v, 90)
      assert loss == 0.0
    end
  end

  # SG3 ValEx rev 8.3.0, P.618-14 A_Rain rows 49, 50, 53, 67 and 68.
  test "tropical rain scaling across elevations, linear tilts and rare exceedance" do
    rows = [
      {{22.9, 0.0, 14.25, 22.2783346840557, 0.0, 0.1, 4.15877866666667, 50.639304},
       [
         slant_km: 10.9699545110118,
         ground_km: 10.1510818130555,
         specific_db_km: 3.32139637766626,
         reduction: 0.549515247349896,
         vertical: 0.946169136421542,
         effective_km: 5.70365635509135,
         a001_db: 18.9441035572536,
         beta: 0.254298302163316,
         loss_db: 8.27164743807979
       ]},
      {{25.78, 0.00861727999508758, 14.25, 52.6789848590306, 0.0, 0.1, 4.56946133333334,
        78.2994993},
       [
         slant_km: 5.7350988942638,
         ground_km: 3.47707648004973,
         specific_db_km: 5.11503463310634,
         reduction: 0.670346947361521,
         vertical: 0.83549400279895,
         effective_km: 3.21206173729211,
         a001_db: 16.4298070299249,
         beta: 0.0511,
         loss_db: 6.29724724380841
       ]},
      {{22.9, 0.0, 14.25, 22.2783346840557, 0.0, 0.001, 4.15877866666667, 50.639304},
       [
         slant_km: 10.9699545110118,
         ground_km: 10.1510818130555,
         specific_db_km: 3.32139637766626,
         reduction: 0.549515247349896,
         vertical: 0.946169136421542,
         effective_km: 5.70365635509135,
         a001_db: 18.9441035572536,
         beta: 0.254298302163316,
         loss_db: 29.9117129575559
       ]},
      {{3.133, 0.0512514559528945, 14.25, 85.8045956575008, 90.0, 0.1, 4.9579744, 99.15117186},
       [
         slant_km: 4.91990657956101,
         ground_km: 0.359931524000707,
         specific_db_km: 6.34173728292606,
         reduction: 0.895120174220056,
         vertical: 0.773784378411275,
         effective_km: 3.40767493165294,
         a001_db: 21.610579162156,
         beta: 0.164335,
         loss_db: 11.0014549162544
       ]},
      {{9.05, 2.5398618775, 14.25, 20.1433580862612, 90.0, 0.1, 4.78390666666667, 42.91007183},
       [
         slant_km: 6.51637243612819,
         ground_km: 6.1177914896264,
         specific_db_km: 2.35032323308422,
         reduction: 0.712494997303,
         vertical: 1.1262326213589,
         effective_km: 5.228966022926,
         a001_db: 12.289760328691,
         beta: 0.471176447776052,
         loss_db: 5.88107131164706
       ]}
    ]

    for {{lat, hs, f, deg, tilt, p, hr, rate}, expected} <- rows do
      {:ok, profile} = Rain.prepare(f, tilt, lat, hr - hs, rate, p)
      {:ok, actual} = Rain.evaluate(profile, deg)
      for {key, value} <- expected, do: close(actual[key], value)
    end
  end

  # SG3 ValEx rev 8.3.0, P.618-14 A_Scint row 21, P.840-9 A_Clouds row 21.
  test "scintillation and liquid water absorption" do
    s = :math.sin(31.076991235657 * :math.pi() / 180)
    {:ok, profile} = Troposphere.scintillation(14.25, 50.3892622222222, 1, 0.65, 1)
    a = Troposphere.scintillation_path(profile, s)
    close(profile.sigma_ref, 0.00863892622222222)
    close(a.length_m, 1936.8463424123)
    close(a.x, 0.00583435544294431)
    close(a.g, 0.970330341352347)
    close(a.sigma, 0.0873106296570012)
    close(a.loss_db, 0.261931888971004)
    # Same site and path, SG3 A_Scint row 24, exceeded for 0.1% of the year.
    {:ok, rare} = Troposphere.scintillation(14.25, 50.3892622222222, 1, 0.65, 0.1)
    close(Troposphere.scintillation_path(rare, s).loss_db, 0.422845379428857)
    {:ok, large} = Troposphere.scintillation(55, 50, 100, 1, 0.01)
    assert Troposphere.scintillation_path(large, 1).loss_db == 0
    {:ok, kl} = Troposphere.liquid_coefficient(6)
    close(kl, 0.031127781854533063)
    close(kl * 0.82359246235649008 / :math.sin(:math.pi() / 12), 0.09905224128740467)
  end

  # SG3 ValEx rev 8.3.0, P.676-13 SpAtt row 28 (sheet input p is dry).
  test "oxygen line sum near the absorption band and away from it" do
    for {f, expected} <- [
          {12, 0.00869826406877357},
          {60, 14.6234747964861},
          {130, 0.0415090835995228}
        ] do
      {:ok, g} = Gas.oxygen(f, 1013.25 + 9.97288878634056, 288.15, 7.5)
      close(g, expected)
    end
  end

  # SG3 ValEx rev 8.3.0, P.676-13 A_Gas_A2_STAT row 24.
  test "statistical oxygen uses mean conditions for gamma and percentile conditions for height",
       ctx do
    one =
      String.replace(
        ctx.one,
        "39.5 1.0 0.0 0.0 0.0",
        "39.5 -2.549964 0.02862760 -0.0006430543 -0.001296508"
      )

    two =
      String.replace(
        ctx.two,
        "39.5 1.0 0.0 0.0 0.0",
        "39.5 0.01830468 0.00008056528 -0.00006450121 0.000008437036"
      )

    {:ok, t} = Coefficients.parse(one, two, "synthetic grid with validation vector")

    {:ok, g} =
      Gas.zenith(
        39.5,
        {1012.08948746004, 298.88248952, 19.6326935802571},
        {1018.36483150363, 302.22048952, 23.2703779529401},
        63.9400293035139,
        t
      )

    close(g.height_km, 5.416849170736557)
    close(g.kv, 0.00914714667451722)
    close(g.oxygen_db, 0.23093649744706)
    close(g.vapour_db, 0.58486882641217)
  end

  # SG3 ValEx rev 8.3.0, P.618-14 Att_Tot rows 26, 29 and 32.
  test "annual combination charges gas plus the quadrature contribution" do
    for {rain, scint, total} <- [
          {0.453809621089594, 0.256729340639239, 0.822003497344345},
          {2.01777435383701, 0.414446732238612, 2.371148082600565},
          {6.32267531737444, 0.615808111746655, 6.665646983391775}
        ] do
      a =
        Atmosphere.totals(
          0.0931817425386552,
          0.0976657436560575,
          0.122773379063252,
          rain,
          scint,
          275
        )

      close(a["total_db"], total)
    end

    close(Atmosphere.totals(0, 0, 0, 0, 10, 275)["sky_temperature_k"], 2.7)
    close(Atmosphere.totals(2000, 0, 0, 0, 0, 275)["sky_temperature_k"], 275)
  end

  test "coefficient reader enforces both grids and hashes original bytes", ctx do
    for bad <- [
          ctx.two,
          "bad\n" <> ctx.one,
          String.replace(ctx.one, "118.75", "118.6"),
          String.replace(ctx.one, "1.0 0.0", "inf 0.0")
        ] do
      assert {:error, _} = Coefficients.parse(bad, ctx.two, "test")
    end

    assert hd(ctx.tables.dataset.members)["sha256"] ==
             Orbital.Artifact.Encoding.sha256_hex(ctx.one)

    one = String.replace(ctx.one, "118.75 1.0", "118.75 3.0")
    {:ok, t} = Coefficients.parse(one, ctx.two, "synthetic")

    for {f, v} <- [{118.5, 1.0}, {118.625, 2.0}, {118.75, 3.0}, {118.875, 2.0}, {119, 1.0}] do
      assert {:ok, {^v, _, _, _}, _} = Coefficients.at(t, f)
    end
  end

  test "site provenance, rain height and humidity inputs" do
    decoded = JSON.decode!(@site)
    assert {:error, _} = site(%{"isotherm_0c_height_km" => 2})
    assert {:error, _} = decoded |> Map.delete("rain_height_km") |> JSON.encode!() |> Site.parse()

    {:ok, site} =
      decoded
      |> Map.drop(~w(rain_height_km median_nwet))
      |> Map.merge(%{
        "isotherm_0c_height_km" => %{"value" => 2, "source" => "isotherm"},
        "humidity_percent" => 50,
        "humidity_temperature_c" => 0
      })
      |> JSON.encode!()
      |> Site.parse()

    close(site.height_difference, 2.36 - 0.03)
    # P.453-14 eqs. 4, 8–9 at freezing, with liquid-water relative humidity.
    close(
      site.nwet,
      (72 / 273.15 + 375_000 / 273.15 ** 2) * 6.1121 * 0.5 * (1 + 0.0001 * (7.2 + 1010 * 0.032))
    )

    assert site.dataset.provenance["field_overrides"]["isotherm_0c_height_km"]["source"] ==
             "isotherm"
  end

  test "probability, domain and omission semantics", ctx do
    for {f, p, reason} <- [
          {0.9, 1, :frequency_out_of_range},
          {56, 1, :frequency_out_of_range},
          {2.2, 1, :invalid_scintillation_mode},
          {8, 0.009, :probability_out_of_range},
          {8, 51, :probability_out_of_range},
          {8, 6, :probability_mismatch}
        ] do
      assert {:error, ^reason} = Atmosphere.prepare(ctx.site, link(f), p, ctx.tables)
    end

    assert {:error, :invalid_scintillation_mode} =
             Atmosphere.prepare(
               ctx.site,
               Map.put(link(4), :scintillation, :omitted),
               1,
               ctx.tables
             )

    {:ok, profile} =
      Atmosphere.prepare(ctx.site, Map.put(link(2.2), :scintillation, :omitted), 1, ctx.tables)

    assert {:error, :elevation_out_of_range} = Atmosphere.evaluate(profile, 4.99)
    assert {:error, :elevation_out_of_range} = Atmosphere.evaluate(profile, 90.1)
    {:ok, a} = Atmosphere.evaluate(profile, 5)
    refute Map.has_key?(a, "scintillation_db")
    assert a["scintillation_status"] == "omitted_below_model_range"
    assert String.ends_with?(a["site_ref"], ctx.site.dataset.sha256)
    assert String.ends_with?(a["coefficients_ref"], ctx.tables.dataset.sha256)

    for p <- [0.01, 1, 5, 5.01, 50] do
      {:ok, site} = site(%{"gas_percent" => max(5, p), "cloud_percent" => max(5, p)})
      {:ok, profile} = Atmosphere.prepare(site, link(8), p, ctx.tables)
      {:ok, a} = Atmosphere.evaluate(profile, 5)
      {:ok, b} = Atmosphere.evaluate(profile, 90)
      assert Map.has_key?(a, "rain_db") == p <= 5
      for term <- ~w(oxygen_db vapour_db cloud_db total_db), do: assert(a[term] >= b[term])
    end

    losses =
      for p <- [0.01, 0.1, 1, 5] do
        {:ok, v} = Atmosphere.prepare(ctx.site, link(8), p, ctx.tables)
        {:ok, a} = Atmosphere.evaluate(v, 25)
        {a["rain_db"], a["scintillation_db"]}
      end

    for [{r1, s1}, {r2, s2}] <- Enum.chunk_every(losses, 2, 1, :discard),
        do: assert(r1 >= r2 and s1 >= s2)
  end
end
