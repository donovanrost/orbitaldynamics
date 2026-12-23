defmodule Orbital.Bench.PlanValidation.DeliveryTest do
  use ExUnit.Case, async: true

  alias Orbital.MissionReference.{
    Attitude.Reference,
    ContactReplay,
    ImagingStudy,
    PlanRevision.Snapshot,
    Resource.DataBudget
  }

  alias Orbital.MissionVerification.PlanValidation.{Budget, Checker, Contacts}

  @frame 125_829_120
  defp recorder, do: ["study", "resources", "assets", "demo-1", Access.at(1), "configuration"]

  setup_all do
    {m, s} = ImagingStudy.inputs!(1, 12)
    {images, links} = Enum.split_with(m["requests"], &(&1["model"] == "imaging"))

    link =
      Enum.find(
        links,
        &(&1["target"]["latitude_deg"] == 50 and &1["target"]["longitude_deg"] == -120)
      )
      |> put_in(["parameters", "transmission", "symbol_rates_sps"], [245_760])

    requests = images ++ [link]
    mission = %{m | "requests" => requests}

    study =
      s
      |> put_in(["contact_plan", "demands", "demo-1", "members"], [link["id"]])
      |> put_in(["contact_plan", "demands", "demo-1", "deliver_within_s"], 15_000)
      |> update_in(["contact_plan", "terminals"], &Map.take(&1, [link["target"]["id"]]))
      |> put_in(tl(recorder()) ++ ["capacity_bit"], @frame)
      |> put_in(
        ["path_constraints", "assets", "demo-1", "activity_modes"],
        Map.new(requests, &{&1["id"], "collect"})
      )
      |> put_in(["resources", "sample_steps_s"], [30])
      |> put_in(["resources", "max_intervals_per_asset"], 10_000)
      |> put_in(["path_constraints", "max_samples_per_segment"], 10_000)
      |> put_in(["path_constraints", "sample_steps_s"], [30])
      |> put_in(["opportunity_search", "max_evaluations"], 100_000)

    study =
      Enum.reduce(
        ~w(resources attitude path_constraints),
        study,
        &put_in(&2, [&1, "max_evaluations"], 1_000_000)
      )

    opts = ImagingStudy.options(mission) |> Keyword.delete(:verification_sink)
    report = Reference.run!(mission, study, opts)
    inputs = %{"mission" => mission, "study" => study, "service_unavailable_asset_ids" => []}
    %{inputs: inputs, report: report}
  end

  test "a jointly displaced target and orientation do not match the declared site", %{
    inputs: i,
    report: r
  } do
    a = Enum.find(r["activities"], &(&1["type"] == "imaging")) || hd(r["activities"])
    q = Enum.find(i["mission"]["requests"], &(&1["id"] == a["request_id"]))
    assert q["model"] == "imaging"
    limits = i["study"]["attitude"]["assets"][a["asset_id"]]
    config = limits["pointing_configurations"]["imaging"]
    alias Orbital.MissionVerification.PlanValidation.JointAttitude
    assert JointAttitude.consistent?(a, q, limits)

    shifted =
      update_in(a, ["attitude_profile", Access.at(0)], fn point ->
        target = [1, 0, 0]

        {:ok, pose} =
          Orbital.Attitude.Alignment.from_direction(
            target,
            Orbital.Foundation.Frame.earth_inertial_j2000(),
            config
          )

        Map.merge(point, %{
          "primary_inertial" => target,
          "target_inertial" => target,
          "quaternion_wxyz" => Tuple.to_list(pose.quaternion)
        })
      end)

    refute JointAttitude.consistent?(shifted, q, limits)
  end

  test "one-frame recorder forces playback between captures and matches sampled FIFO", %{
    inputs: i,
    report: r
  } do
    assert :ok = ContactReplay.verify!(i["mission"], i["study"], r)
    assert :ok = Contacts.verify(i, r)
    result = Checker.snapshot(Snapshot.new!(i, r))
    assert result["status"] == "passed", inspect(result["issues"])
    budget = DataBudget.build(i["study"], r)
    assert :ok = Budget.verify(i, r, budget)
    history = r["contact_allocation"]["inventory"]["demo-1"]
    products = history["products"]
    assert [first, second] = products
    assert_in_delta first["latency_s"], 7965.90406, 0.01
    assert first["late_bit"] == 0
    assert second["late_bit"] == @frame
    assert r["contact_allocation"]["demands"]["demo-1"]["unmet"] == @frame
    assert Enum.max(Enum.map(history["backlog_s_bit"], &List.last/1)) == @frame

    for p <- products do
      source = budget["spacecraft"]["demo-1"]["sources"][p["activity_id"]]
      assert source["product_latency_s"] == p["latency_s"]
      assert source["backlog_bit"] == p["remaining_bit"]
    end
  end

  test "joint audit rejects overspending and changed token balances", %{inputs: i, report: r} do
    exhausted =
      put_in(i, ["mission", "assets", Access.at(0), "resource_budgets", "observation_tokens"], 1)

    assert {:error, "capture_budget"} = Contacts.verify(exhausted, r)
    changed = put_in(r, ["remaining_resource_budgets", "demo-1", "observation_tokens"], 0)
    assert {:error, "capture_budget"} = Contacts.verify(i, changed)
  end

  test "capacity and capture volume are independent of the stored ledger", %{inputs: i, report: r} do
    overflow = put_in(i, recorder() ++ ["capacity_bit"], @frame - 1)
    assert {:error, "recorder_overflow"} = Contacts.verify(overflow, r)

    smaller =
      put_in(
        i,
        ["mission", "assets", Access.at(0), "payloads", "imaging", "compression_ratio"],
        2
      )

    assert {:error, "delivery_before_capture"} = Contacts.verify(smaller, r)

    [first | _] = r["contact_allocation"]["inventory"]["demo-1"]["products"]

    early =
      put_in(
        r,
        ["contact_allocation", "inventory", "demo-1", "slices", Access.at(0), "starts_at_s"],
        first["capture_end_s"] - 1
      )

    assert {:error, "delivery_before_capture"} = Contacts.verify(i, early)

    fractional =
      put_in(
        i,
        ["mission", "assets", Access.at(0), "payloads", "imaging", "compression_ratio"],
        7
      )

    assert {:error, "joint_frame_bits"} = Contacts.verify(fractional, r)

    forged =
      update_in(
        r,
        ["contact_allocation", "inventory", "demo-1", "slices", Access.at(0), "volume_bit"],
        &(&1 + 1)
      )

    assert {:error, "delivery_trace"} = Contacts.verify(i, forged)
    forged = put_in(r, ~w(contact_allocation demands demo-1 unmet), 0)
    assert {:error, "delivery_deadline"} = Contacts.verify(i, forged)
  end

  test "reject overlap, infeasible motion, broken joins and wrong camera pointing", %{
    inputs: i,
    report: r
  } do
    [first | _] = r["activities"]
    overlap = put_in(r, ["activities", Access.at(1), "starts_at_s"], first["ends_at_s"] - 1)
    assert {:error, "attitude_overlap"} = Contacts.verify(i, overlap)
    slow = put_in(i, ~w(study attitude assets demo-1 max_accel_deg_s2), 0.001)
    assert {:error, "slew_limits"} = Contacts.verify(slow, r)

    broken =
      put_in(
        r,
        ["activities", Access.at(0), "attitude_profile", Access.at(0), "quaternion_wxyz"],
        [1, 0, 0, 0]
      )

    assert {:error, "pointing_law"} = Contacts.verify(i, broken)

    altered =
      put_in(
        r,
        ["activities", Access.at(0), "attitude_profile", Access.at(0), "primary_inertial"],
        [1, 0, 0]
      )

    assert {:error, "pointing_law"} = Contacts.verify(i, altered)

    discontinuous =
      put_in(
        r,
        [
          "activities",
          Access.at(0),
          "attitude_profile",
          Access.at(0),
          "angular_velocity_inertial_deg_s"
        ],
        [0.1, 0.2, 0.3]
      )

    assert {:error, "attitude_continuity"} = Contacts.verify(i, discontinuous)

    assert_raise ArgumentError, ~r/activity pointing/, fn ->
      ContactReplay.verify!(i["mission"], i["study"], broken)
    end
  end

  test "link samples belong to the flown downlink and must close", %{inputs: i, report: r} do
    early =
      update_in(
        r,
        ["contact_allocation", "sessions", Access.at(0), "samples", Access.at(0), "epoch_s"],
        &(&1 - 1)
      )

    assert {:error, "sample_epochs"} = Contacts.verify(i, early)

    weak =
      put_in(
        i,
        ["mission", "requests", Access.at(-1), "parameters", "terminal_g_over_t_db_k"],
        -100
      )

    assert {:error, "link_margin"} = Contacts.verify(weak, r)
  end
end
