defmodule Orbital.MissionVerification.PlanValidation.ResourceTimelineTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionVerification.PlanValidation.{JointAttitude, ResourceTimeline}

  test "a sub-epoch phase occupies no resource interval but a one-ulp gap is rejected" do
    origin = 820_522_040.0
    ulp = :math.pow(2, -23)
    path = %{"transition_mode" => "turn", "modes" => %{"turn" => %{}}}

    limits = %{
      "initial" => phase("hold", 0, 0),
      "max_rate_deg_s" => 1,
      "max_accel_deg_s2" => 1,
      "settling_s" => 0
    }

    inputs = %{
      "mission" => %{"requests" => []},
      "study" => %{
        "horizon" => %{
          "starts_at_s" => origin,
          "ends_at_s" => origin + 2,
          "terminals" => %{"sat" => %{"mode" => "turn"}}
        },
        "attitude" => %{"assets" => %{"sat" => limits}},
        "path_constraints" => %{"assets" => %{"sat" => path}}
      }
    }

    report = fn start ->
      phases = [
        phase("slew_accelerate", 0, 1),
        phase("slew_cruise", 1, 1 + ulp / 4),
        phase("slew_decelerate", start, 2)
      ]

      plan = %{
        "source_epoch_s" => origin,
        "destination_epoch_s" => origin + 2,
        "phases" => phases
      }

      coverage = %{"assets" => %{"sat" => %{"terminal_motion" => plan}}}

      %{
        "activities" => [],
        "attitude_planning" => %{"transitions" => [], "horizon_coverage" => coverage}
      }
    end

    assert [%{b: t, phase: "slew_accelerate"}, %{a: t, phase: "slew_decelerate"}] =
             ResourceTimeline.segments(inputs, report.(1 + ulp / 4), "sat")

    assert t == origin + 1
    valid = report.(1 + ulp / 4)
    assert :ok = JointAttitude.check!(inputs, valid, "sat", [], %{})

    forged =
      put_in(
        valid,
        ~w(attitude_planning horizon_coverage assets sat terminal_motion phases) ++
          [Access.at(2), "quaternion_wxyz"],
        [0, 1, 0, 0]
      )

    assert catch_throw(JointAttitude.check!(inputs, forged, "sat", [], %{})) ==
             {:contact_check, "attitude_continuity"}

    assert_raise ArgumentError, ~r/partition/, fn ->
      ResourceTimeline.segments(inputs, report.(1 + ulp), "sat")
    end
  end

  defp phase(kind, a, b),
    do: %{
      "kind" => kind,
      "starts_after_s" => a,
      "ends_after_s" => b,
      "quaternion_wxyz" => [1, 0, 0, 0],
      "angular_velocity_inertial_deg_s" => [0, 0, 0],
      "angular_acceleration_inertial_deg_s2" => [0, 0, 0]
    }
end
