defmodule Orbital.Bench.PassCapacityTest do
  use ExUnit.Case, async: true
  alias Orbital.Attitude.PassGeometry
  alias Orbital.Astro.Topocentric
  alias Orbital.Astro.FrameTransform.Prepared
  alias Orbital.Foundation.{Epoch, Frame, StateVector}
  alias Orbital.Link.{PassCapacity, PassExample}
  alias Orbital.Contacts.ContactPlanning.{ContactAllocation, LinkCapacity}
  alias Orbital.Campaign.Planner.{HardFeasibility, LocalSearchSupport}
  alias Orbital.MissionAnalysis.Resource.DataStorage

  test "shared daily orientation preserves physical pass crossings and capacity" do
    alias Orbital.Bench.PhysicalPass
    timeline = PhysicalPass.timeline(PhysicalPass.series())
    exact = %{timeline | cip: :exact}
    site = PhysicalPass.reference_site(exact)
    at = PhysicalPass.orbit(0, 0, 0)
    config = PassCapacity.prepare(PassExample.declaration(), PassExample.policy())

    [a, b] =
      for source <- [exact, timeline] do
        geometry = PhysicalPass.geometry(site, at, source, :nadir_fixed)
        PhysicalPass.build(PassExample.contact(), config, geometry, source, :nadir_fixed, 10)
      end

    assert a["supported_bits"] > 0
    assert a["geometry_source"]["state"] != b["geometry_source"]["state"]
    assert PhysicalPass.differences(a, b).crossing_s <= 0.001
  end

  test "propagated geometry supplies planning, trusted feasibility and allocated playback" do
    radius = 6878
    omega = :math.sqrt(398_600.4418 / radius ** 3)

    state = fn t ->
      phase = omega * (t - 300)
      {c, s} = {:math.cos(phase), :math.sin(phase)}

      {StateVector.new!(
         {radius * c, radius * s, 0},
         {-radius * omega * s, radius * omega * c, 0},
         Epoch.new!(t, :tdb),
         Frame.gcrf()
       ), %Prepared{matrix: {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}}}
    end

    site = Topocentric.prepare({6378, 0, 0}, 0, 0)
    geometry = PassGeometry.sampler(site, state, :nadir_fixed, :tracking)
    config = PassCapacity.prepare(PassExample.declaration(), PassExample.policy())
    contact = PassExample.contact()

    pass =
      PassCapacity.build(contact, config, geometry, PassExample.source(), PassExample.controls())

    contact = Map.put(contact, "downlink_pass_capacity", pass)
    mb = pass["supported_bits"] / 8.0e6
    assert mb > 0
    report = LinkCapacity.report([contact], [])
    assert report["downlink_pass_capacities"] == [pass]
    assert report["estimated_throughput_mb"] == mb
    assert {:ok, %{"status" => "pass"}} = Orbital.Artifact.Catalog.validate(report)
    {allocated, allocation} = ContactAllocation.allocate_contacts([contact], [])
    assert [row] = allocation["rows"]
    assert row["candidate_downlink_mb"] == mb
    assert {:ok, %{"status" => "pass"}} = Orbital.Artifact.Catalog.validate(allocation)
    playback = PassCapacity.recorder_rows(allocated)
    assert playback == PassCapacity.recorder_rows([row])
    assert_raise ArgumentError, fn -> PassCapacity.recorder_rows([contact]) end

    assert {:ok, _, _} =
             DataStorage.prepare(nil, nil, %{
               "downlink_contacts" => playback,
               "capacity_bit" => 1.0e10,
               "max_write_bit_s" => 1.0e8,
               "max_read_bit_s" => 1.0e8
             })

    assert Enum.sum(for r <- playback, do: (r["ends_at_s"] - r["starts_at_s"]) * r["rate_bit_s"]) ==
             pass["supported_bits"]

    [alt | _] = LocalSearchSupport.alternatives()
    id = alt["id"]

    options =
      LocalSearchSupport.hard_feasibility(alternatives: [alt])
      |> LocalSearchSupport.update_candidate(id, fn c ->
        Map.put(c, "downlink_pass_capacity", pass)
      end)
      |> LocalSearchSupport.rebuild_registry(
        &put_in(&1, [id, "downlink_link_budget_id"], pass["id"])
      )

    result = HardFeasibility.evaluate(alt, HardFeasibility.prepare(options, [alt]))

    assert Enum.any?(
             result["threshold_evaluations"],
             &(&1["source_contract"] == "downlink_pass_capacity.v1" and
                 &1["supported_volume_mb"] == mb)
           )
  end

  test "spacecraft and ground mount quaternions match the antenna library" do
    alias Orbital.Foundation.{Quaternion, Vector3}
    alias Orbital.Link.Antenna.Mount
    alias Orbital.Astro.EarthOrientation.Matrix
    state = StateVector.new!({6878, 500, 400}, {0, 7, 0}, Epoch.new!(0, :tt), Frame.gcrf())
    identity = %Prepared{matrix: {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}}
    site = Topocentric.prepare({6378, 0, 0}, 0, 0)

    mounts = %{
      spacecraft: Quaternion.from_euler("XYZ", {20, 35, -70}),
      ground: Quaternion.from_euler("YXZ", {15, 50, 30})
    }

    frame =
      PassGeometry.sampler(
        site,
        fn _ -> {state, identity} end,
        fn _ -> {1, 0, 0, 0} end,
        :enu_fixed,
        mounts
      ).(0)

    incoming = Vector3.scale(frame.los, -1)

    for {axes, common, q, local} <- [
          {frame.spacecraft_axes, frame.los, mounts.spacecraft, frame.los},
          {frame.ground_axes, incoming, mounts.ground, Matrix.rotate(site.basis, incoming)}
        ] do
      actual = Mount.direction(axes, common)
      expected = Mount.direction(Mount.prepare(q), local)
      assert_in_delta Vector3.norm(Vector3.subtract(actual, expected)), 0, 1.0e-12
    end
  end
end
