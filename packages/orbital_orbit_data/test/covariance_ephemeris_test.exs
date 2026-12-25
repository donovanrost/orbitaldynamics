defmodule Orbital.OrbitData.CovarianceEphemerisTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Scenario, StateCovariance}
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Ccsds.Oem
  alias Orbital.Foundation.{Epoch, Frame, Matrix, Spacecraft, StateVector}
  alias Orbital.OrbitData.CovarianceEphemeris

  test "multiple OEM epochs preserve the Cartesian marginal and named RTN kinematics" do
    st =
      StateVector.new!(
        {7000, 0, 0},
        {0, 7.5, 0},
        Epoch.new!(0, :utc),
        Frame.earth_inertial_j2000()
      )

    s = Scenario.new!(:oem, Spacecraft.new!(:sat, 100), st, duration_s: 60, output_step_s: 30)

    {:ok, c} =
      StateCovariance.new(
        st,
        {:factor, Matrix.diagonal([0.01, 0.02, 0.015, 0.0001, 0.0002, 0.00015])}
      )

    {:ok, r} =
      Numerical.propagate_covariance(
        s,
        [{Numerical.Gravity, [degree: 0]}],
        {Numerical.RK4, [max_step_s: 5]},
        c
      )

    info = %{
      object_name: "Example",
      object_id: "2024-001A",
      creation_date: "2024-04-12T12:00:00Z",
      originator: "Example"
    }

    for {frame, label, opts} <- [
          {Frame.mod_fk5(), "MOD", []},
          {Frame.tod_fk5(), "TOD", []},
          {Frame.gtod_fk5(), "TDR", []},
          {Frame.tod(), "TOD", [convention: :iau_2006_2000a]}
        ] do
      states = Enum.map(r.trajectory.states, &%{&1 | frame: frame})
      covs = Enum.map(r.covariances, &%{&1 | frame: frame})
      arc = %{r | trajectory: %{r.trajectory | states: states}, covariances: covs}
      assert {:ok, msg} = CovarianceEphemeris.oem(arc, info, opts)
      assert {:ok, bytes} = Oem.encode(msg)
      assert {:ok, %Oem{segments: [segment]}} = Oem.decode(bytes)
      assert segment.metadata["REF_FRAME"] == label

      assert {:ok, %{frame: ^frame}} =
               CovarianceEphemeris.seed(
                 Enum.at(segment.covariances, 0),
                 segment,
                 hd(states),
                 opts
               )
    end

    acceleration = fn s ->
      Orbital.Foundation.Vector3.scale(
        s.position_km,
        -398_600.4418 / Orbital.Foundation.Vector3.norm(s.position_km) ** 3
      )
    end

    for options <- [
          [],
          [covariance_frame: {:rtn, :inertial}],
          [covariance_frame: {:rtn, :rotating}, acceleration: acceleration]
        ],
        format <- [:kvn, :xml] do
      assert {:ok, msg} = CovarianceEphemeris.oem(r, info, options)
      assert {:ok, encoded} = Oem.encode(msg, format: format)

      if path = System.get_env("COVARIANCE_OEM_XML"),
        do: if(format == :xml, do: File.write!(path, encoded))

      assert {:ok, %Oem{segments: [seg]}} = Oem.decode(encoded)
      assert Enum.count(seg.states) == 3

      for {block, s, c} <- Enum.zip([seg.covariances, r.trajectory.states, r.covariances]) do
        assert {:ok, seed} =
                 CovarianceEphemeris.seed(block, seg, s, acceleration: acceleration.(s))

        for {x, y} <-
              Enum.zip(
                List.flatten(StateCovariance.matrix(c)),
                List.flatten(StateCovariance.matrix(seed))
              ) do
          assert_in_delta x, y, 1.0e-15
        end
      end
    end
  end
end
