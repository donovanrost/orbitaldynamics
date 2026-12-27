defmodule Orbital.Radiation.DoseOracleTest do
  use ExUnit.Case, async: true
  alias Orbital.Radiation.{Dose, Orbit, Mission}
  @moduletag :integration
  @depths [0.05, 0.1, 0.2, 0.5, 1, 2, 3, 5, 8, 10, 15, 20]

  unless System.get_env("SHIELDOSE_DATA") &&
           Enum.all?(
             ~w(protbas2.dat elbrbas2.dat),
             &File.regular?(Path.join(System.fetch_env!("SHIELDOSE_DATA"), &1))
           ) do
    @moduletag skip: "Set SHIELDOSE_DATA to the directory with both dose databases"
  end

  setup_all do
    dir = System.fetch_env!("SHIELDOSE_DATA")
    [p, e] = Enum.map(~w(protbas2.dat elbrbas2.dat), &File.read!(Path.join(dir, &1)))
    %{tables: Dose.tables!(p, e)}
  end

  defp source(kind, lo, hi, scale, alpha) do
    es = for i <- 0..59, do: lo * (hi / lo) ** (i / 59)

    %{
      label: kind,
      species: kind,
      energies_mev: es,
      differential_fluence: Enum.map(es, &(scale * :math.exp(-&1 / alpha)))
    }
  end

  test "sparse oracle components with 1001 integration points", %{tables: tables} do
    sources = [
      source(:electron, 0.04, 6.99984375, 1.0e10, 0.6),
      source(:proton, 0.1, 400.0, 1.0e8, 50)
    ]

    detectors = %{1 => :aluminum, 3 => :silicon, 7 => :gaas, 11 => :water}

    for {[id, nuclear], lines} <-
          Path.join(__DIR__, "fixtures/dose.ref")
          |> File.stream!()
          |> Enum.map(&String.split/1)
          |> Enum.group_by(&Enum.take(&1, 2)) do
      m =
        Dose.prepare!(tables,
          depths: @depths,
          depth_unit: :mm_al,
          detector: Map.fetch!(detectors, String.to_integer(id)),
          nuclear:
            elem({:none, :attenuation, :attenuation_neutron}, String.to_integer(nuclear) - 1)
        )

      d = Dose.fold(m, sources).dose_rad

      for [_, _, index | expected] <- lines do
        values =
          for k <- [:electron, :bremsstrahlung, :proton],
              g <- [:semi_infinite, :finite_slab, :solid_sphere],
              do: Enum.at(d[g][k], String.to_integer(index))

        for {value, word} <- Enum.zip(values, expected) do
          {ref, ""} = Float.parse(word)
          assert_in_delta value, ref, abs(ref) * 1.0e-6 + 1.0e-19
        end
      end
    end
  end

  test "finite slabs lose photon backscatter across all detectors", %{tables: tables} do
    depths =
      [
        1.0e-6,
        2.0e-6,
        5.0e-6,
        1.0e-5,
        2.0e-5,
        5.0e-5,
        1.0e-4,
        2.0e-4,
        5.0e-4,
        0.001,
        0.1,
        0.2,
        0.5,
        0.7,
        1,
        1.25,
        1.5,
        1.75,
        2,
        2.5,
        3,
        3.5,
        4,
        4.5,
        5
      ] ++ Enum.to_list(6..50)

    electron = source(:electron, 0.04, 6.99984375, 1.0e10, 0.6)

    for detector <- [
          :aluminum,
          :graphite,
          :silicon,
          :air,
          :bone,
          :caf2,
          :gaas,
          :lif,
          :sio2,
          :tissue,
          :water
        ] do
      m = Dose.prepare!(tables, depths: depths, depth_unit: :g_cm2, detector: detector)
      d = Dose.fold(m, [electron]).dose_rad

      for {finite, semi} <- Enum.zip(d.finite_slab.bremsstrahlung, d.semi_infinite.bremsstrahlung) do
        assert finite > 0 and finite <= semi * 1.0001
      end
    end
  end

  unless System.get_env("RADIATION_DATA") &&
           Enum.all?(
             ~w(ae8max.asc ap8min.asc jensen_cain_62.dat),
             &File.regular?(Path.join(System.fetch_env!("RADIATION_DATA"), &1))
           ) do
    @tag skip: "Set RADIATION_DATA for the mission comparison"
  end

  test "propagated LEO and transfer at 60 seconds", %{tables: tables} do
    m = Dose.prepare!(tables, depths: @depths, depth_unit: :mm_al, detector: :silicon)

    phases =
      for k <- [:leo, :gto],
          do: %{
            label: k,
            source: Orbit.source(k),
            electron: Orbit.model(:ae8max),
            proton: Orbit.model(:ap8min),
            step_s: 60
          }

    result = Mission.dose(m, phases)

    # IRBEM b334492 shieldose2 with the same mission-integrated spectra,
    # unit duration, 1001 points and twice column three at 3 mm Al.
    for {phase, expected} <-
          Enum.zip(result.phases, [
            [0.15863660201312, 0.15732325768467, 0.42863288626829],
            [29.27873803732338, 19.75235416825434, 264.38436730057765]
          ]) do
      for {g, v} <- Enum.zip([:semi_infinite, :finite_slab, :solid_sphere], expected),
          do: assert_in_delta(Enum.at(phase.dose_rad[g].total, 6), v, abs(v) * 1.0e-6)
    end
  end
end
