defmodule Orbital.Contacts.ContactsSmokeTest do
  use ExUnit.Case, async: true

  alias Orbital.Contacts.ContactIdentity
  alias Orbital.Contacts.ContactPlanning.CommandWindow
  alias Orbital.Contacts.GroundNetwork.StationCalendar

  defp downlink(id, station) do
    %{
      "id" => id,
      "type" => "downlink",
      "ground_station_id" => station,
      "spacecraft_id" => "sc_1",
      "starts_at_s" => 100.0,
      "ends_at_s" => 200.0
    }
  end

  describe "StationCalendar.overlay_contacts/3" do
    test "annotates only the contacts that overlap a maintenance entry on their station" do
      calendar = [
        %{
          "id" => "maint_1",
          "ground_station_id" => "dss_14",
          "starts_at_s" => 150.0,
          "ends_at_s" => 300.0,
          "availability" => "maintenance"
        }
      ]

      {annotated, report} =
        StationCalendar.overlay_contacts(
          [downlink("dl_1", "dss_14"), downlink("dl_2", "dss_43")],
          calendar
        )

      assert report["schema_contract"] == "station_calendar_report.v2"
      assert report["input_contact_count"] == 2
      assert report["calendar_entry_count"] == 1
      assert report["affected_contact_count"] == 1
      assert report["affected_contact_availability_counts"] == %{"unavailable" => 1}
      assert report["affected_duration_s"] == 50.0

      [affected] = report["affected_contacts"]
      assert affected["contact_id"] == "dl_1"
      assert affected["overlap_starts_at_s"] == 150.0
      assert affected["required_operator_action"] == "review_station_availability"

      [first, second] = annotated
      assert first["station_availability"] == "unavailable"
      assert first["station_calendar_entry_id"] == "maint_1"
      refute Map.has_key?(second, "station_availability")
    end

    test "is a report-only overlay: contacts are never dropped" do
      calendar = [
        %{
          "id" => "maint_1",
          "ground_station_id" => "dss_14",
          "starts_at_s" => 0.0,
          "ends_at_s" => 1_000.0,
          "availability" => "maintenance"
        }
      ]

      {annotated, _report} =
        StationCalendar.overlay_contacts([downlink("dl_1", "dss_14")], calendar)

      assert length(annotated) == 1
    end

    test "rejects non-list contacts" do
      assert_raise ArgumentError, fn -> StationCalendar.overlay_contacts(:nope, []) end
    end
  end

  describe "CommandWindow.report/2" do
    test "keeps command and health-check windows and ignores other activities" do
      activities = [
        %{
          "id" => "cmd_1",
          "type" => "command",
          "starts_at_s" => 100.0,
          "ends_at_s" => 110.0,
          "ground_station_id" => "dss_14"
        },
        %{"id" => "coast", "type" => "coast", "starts_at_s" => 0.0, "ends_at_s" => 50.0},
        %{"id" => "hc_1", "type" => "health_check", "starts_at_s" => 200.0, "ends_at_s" => 210.0}
      ]

      report = CommandWindow.report(activities)

      assert report["schema_contract"] == "command_window_report.v2"
      assert report["window_count"] == 2
      assert report["command_count"] == 1
      assert report["health_check_count"] == 1
      assert Enum.map(report["rows"], & &1["activity_id"]) == ["cmd_1", "hc_1"]
      assert Enum.map(report["rows"], & &1["rank"]) == [1, 2]

      assert report["assumptions"]["boundary"] ==
               "artifact_only_no_schedule_mutation_or_command_execution"

      assert Enum.all?(report["rows"], &(&1["execution_boundary"] == "planned_not_commanded"))
    end

    test "is deterministic and passes an existing report through unchanged" do
      activities = [
        %{"id" => "cmd_1", "type" => "command", "starts_at_s" => 1.0, "ends_at_s" => 2.0}
      ]

      report = CommandWindow.report(activities)

      assert report == CommandWindow.report(activities)
      assert CommandWindow.report(report) == report
    end

    test "rejects input that is neither activities nor a report" do
      assert_raise ArgumentError, fn -> CommandWindow.report(:nope) end
    end
  end

  describe "ContactIdentity" do
    test "derives direction from type, defaulting to downlink" do
      assert ContactIdentity.direction(%{"type" => "command"}) == "command"
      assert ContactIdentity.direction(%{"direction" => "uplink"}) == "uplink"
      assert ContactIdentity.direction(%{}) == "downlink"
    end

    test "reads stable station ids" do
      assert ContactIdentity.ground_station_id(downlink("dl_1", "dss_14")) == "dss_14"
    end
  end

  test "the package registers its artifact catalogue" do
    assert Orbital.Contacts.ArtifactCatalog in Application.fetch_env!(
             :orbital_contacts,
             :artifact_catalogs
           )
  end
end
