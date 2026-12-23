defmodule Orbital.MissionVerification.PlanValidation.JointAttitude do
  @moduledoc "Check saved acquisition and playback joins against the declared spacecraft limits."
  import Orbital.MissionVerification.PlanValidation.Radio, only: [check!: 2]
  alias Orbital.MissionVerification.PlanValidation.ResourceTimeline

  def check!(inputs, r, id, events, requests) do
    study = inputs["study"]
    limits = study["attitude"]["assets"][id]
    transitions = Enum.filter(r["attitude_planning"]["transitions"], &(&1["asset_id"] == id))
    check!("transition_binding", length(transitions) == length(events))

    {_, time} =
      Enum.zip(events, transitions)
      |> Enum.reduce({:null, study["horizon"]["starts_at_s"]}, fn {a, tr}, {last, t} ->
        q = requests[a["request_id"]]

        check!(
          "activity_binding",
          a["type"] == q["activity_type"] and
            is_map(limits["pointing_configurations"][q["model"]]) and
            a["starts_at_s"] >= q["starts_at_s"] and a["ends_at_s"] <= q["ends_at_s"]
        )

        check!("attitude_overlap", t <= a["starts_at_s"])

        check!(
          "transition_binding",
          tr["from_activity_id"] == last and tr["to_activity_id"] == a["id"] and
            tr["source_epoch_s"] == t and tr["destination_epoch_s"] == a["starts_at_s"]
        )

        phases!(tr, limits)
        profile = a["attitude_profile"]
        step = study["attitude"]["profile_step_s"]
        count = floor((a["ends_at_s"] - a["starts_at_s"]) / step)
        check!("profile_binding", count in 0..10_000)

        epochs =
          (Enum.map(0..count, &(a["starts_at_s"] + &1 * step)) ++ [a["ends_at_s"]])
          |> Enum.uniq_by(&(&1 * 1.0))
          |> Enum.sort()

        check!(
          "profile_binding",
          Enum.map(profile, & &1["epoch_s"]) == epochs and
            hd(profile)["epoch_s"] == a["starts_at_s"] and
            List.last(profile)["epoch_s"] == a["ends_at_s"] and
            Enum.all?(Enum.chunk_every(profile, 2, 1, :discard), fn [x, y] ->
              x["epoch_s"] < y["epoch_s"]
            end)
        )

        check!("pointing_law", consistent?(a, q, limits))
        Enum.each(profile, &limits!(&1, limits))
        {a["id"], a["ends_at_s"]}
      end)

    terminal = r["attitude_planning"]["horizon_coverage"]["assets"][id]["terminal_motion"]

    if is_map(terminal) do
      check!(
        "transition_binding",
        terminal["source_epoch_s"] == time and
          terminal["destination_epoch_s"] == study["horizon"]["ends_at_s"]
      )

      phases!(terminal, limits)
    end

    segments =
      try do
        ResourceTimeline.segments(inputs, r, id)
      rescue
        _ -> throw({:contact_check, "attitude_partition"})
      end

    final =
      Enum.reduce(segments, limits["initial"], fn seg, prev ->
        a = ResourceTimeline.pose(seg, seg.a)
        b = ResourceTimeline.pose(seg, seg.b)
        join!(prev, a)
        limits!(a, limits)
        limits!(b, limits)

        if seg.phase in ["hold", "settle"],
          do:
            check!(
              "slew_limits",
              norm(a["angular_velocity_inertial_deg_s"]) +
                norm(b["angular_velocity_inertial_deg_s"]) < 1.0e-7
            )

        b
      end)

    target = study["horizon"]["terminals"][id]

    if target["strategy"] == "fixed_inertial",
      do: join!(final, Map.put(target, "angular_velocity_inertial_deg_s", [0, 0, 0]))

    :ok
  end

  alias Orbital.Foundation.{Quaternion, Arguments}
  alias Orbital.Foundation.Vector3, as: V

  def consistent?(a, q, limits) do
    law = a["pointing_law"]
    config = limits["pointing_configurations"][q["model"]]
    mount = Quaternion.new!(config["body_to_payload_quaternion"])
    ref = Arguments.unit!(config["roll_reference_inertial"], "roll")

    site = q["target"]

    {_, ground} =
      Orbital.Foundation.Ellipsoid.site(
        Orbital.Foundation.Ellipsoid.wgs84(),
        site["latitude_deg"],
        site["longitude_deg"],
        site["altitude_km"]
      )

    law["source"] == a["request_id"] and
      Quaternion.distance_deg(law["body_to_payload_quaternion"], mount) < 1.0e-9 and
      near?(ref, law["secondary"]) and
      Enum.all?(a["attitude_profile"], fn p ->
        z = Arguments.unit!(p["primary_inertial"], "primary")
        y = Arguments.unit!(V.cross(z, ref), "cross track")
        x = V.cross(y, z)

        payload =
          Quaternion.multiply(Quaternion.new!(p["quaternion_wxyz"]), Quaternion.inverse(mount))

        site_geometry?(p, ground) and near?(ref, p["secondary_inertial"]) and
          near?(z, Quaternion.rotate(payload, {0, 0, 1})) and
          near?(x, Quaternion.rotate(payload, {1, 0, 0})) and
          case q["model"] do
            "imaging" ->
              law["primary"] == "site" and near?(z, p["target_inertial"])

            "illumination" ->
              law["primary"] == %{"bisector" => ["sun", "site"]} and
                near?(
                  z,
                  Arguments.unit!(
                    V.add(List.to_tuple(p["sun_inertial"]), List.to_tuple(p["target_inertial"])),
                    "normal"
                  )
                )

            "transceiver" ->
              law["primary"] == "nadir" and
                near?(z, Arguments.unit!(V.scale(List.to_tuple(p["position_km"]), -1), "nadir"))
          end
      end)
  rescue
    _ -> false
  end

  defp site_geometry?(p, {gx, gy, gz}) do
    [i, j, k] = Enum.map(p["to_fixed"], &List.to_tuple/1)
    site = V.add(V.scale(i, gx), V.add(V.scale(j, gy), V.scale(k, gz)))
    r = List.to_tuple(p["position_km"])

    abs(V.norm(i) - 1) < 1.0e-8 and abs(V.norm(j) - 1) < 1.0e-8 and
      abs(V.dot(i, j)) < 1.0e-8 and near?(V.cross(i, j), k) and
      near?(Arguments.unit!(V.subtract(site, r), "site line of sight"), p["target_inertial"])
  end

  defp near?(a, b) when is_list(b), do: near?(a, List.to_tuple(b))
  defp near?(a, b), do: V.norm(V.subtract(a, b)) < 1.0e-8

  defp phases!(tr, limits) do
    phases = tr["phases"]

    check!(
      "slew_duration",
      hd(phases)["starts_after_s"] == 0 and
        abs(
          List.last(phases)["ends_after_s"] - (tr["destination_epoch_s"] - tr["source_epoch_s"])
        ) < 1.0e-6 and
        Enum.all?(Enum.chunk_every(phases, 2, 1, :discard), fn [a, b] ->
          abs(a["ends_after_s"] - b["starts_after_s"]) < 1.0e-7
        end)
    )

    check!(
      "slew_duration",
      Enum.all?(phases, fn p ->
        p["kind"] in ~w(brake hold slew_accelerate slew_cruise slew_decelerate settle ramp_to_tracking) and
          p["ends_after_s"] >= p["starts_after_s"] and is_nil(p["source_phase"])
      end)
    )

    # The closed-form Hamilton increment assumes a fixed rotation axis.
    for phase <- phases do
      limits!(phase, limits)
      [x, y, z] = phase["angular_velocity_inertial_deg_s"]
      [a, b, c] = phase["angular_acceleration_inertial_deg_s2"]
      check!("slew_axis", norm([y * c - z * b, z * a - x * c, x * b - y * a]) < 1.0e-7)
    end

    for phase <- phases,
        phase["kind"] == "settle",
        do:
          check!(
            "slew_settling",
            phase["ends_after_s"] - phase["starts_after_s"] + 1.0e-8 >= limits["settling_s"]
          )

    check!(
      "slew_settling",
      limits["settling_s"] == 0 or Enum.any?(phases, &(&1["kind"] == "settle"))
    )
  end

  defp join!(a, b) do
    q = a["quaternion_wxyz"]
    u = b["quaternion_wxyz"]

    check!(
      "attitude_continuity",
      min(distance(q, u), distance(q, Enum.map(u, &(-&1)))) < 1.0e-6 and
        distance(a["angular_velocity_inertial_deg_s"], b["angular_velocity_inertial_deg_s"]) <
          1.0e-6
    )
  end

  defp limits!(pose, limits) do
    check!(
      "slew_limits",
      length(pose["quaternion_wxyz"]) == 4 and
        length(pose["angular_velocity_inertial_deg_s"]) == 3 and
        length(pose["angular_acceleration_inertial_deg_s2"]) == 3 and
        abs(norm(pose["quaternion_wxyz"]) - 1) < 1.0e-7 and
        norm(pose["angular_velocity_inertial_deg_s"]) <= limits["max_rate_deg_s"] + 1.0e-7 and
        norm(pose["angular_acceleration_inertial_deg_s2"]) <= limits["max_accel_deg_s2"] + 1.0e-7
    )
  end

  defp distance(x, y), do: norm(Enum.zip_with(x, y, &-/2))
  defp norm(v), do: :math.sqrt(Enum.sum_by(v, &(&1 * &1)))
end
