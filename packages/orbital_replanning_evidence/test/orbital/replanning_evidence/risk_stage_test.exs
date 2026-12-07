defmodule Orbital.ReplanningEvidence.RiskStageTest do
  use ExUnit.Case, async: true

  alias Orbital.{
    ReplanningEvidence.Families.Risk,
    CampaignEvidence.Families.RiskContext,
    CampaignEvidence.Families.RiskKinds
  }

  alias Orbital.ReplanningEvidence.EventRiskIndicator

  describe "risk context registry" do
    test "the context keys of every family are distinct" do
      keys = RiskContext.all_context_keys()
      assert keys == Enum.uniq(keys)
      assert length(keys) > 900
    end

    test "a context is a family or a group of families" do
      assert :validation_refresh in RiskContext.contexts()
      refute :freshness in RiskContext.contexts()
      assert length(RiskContext.contexts()) == 30

      risks = [%{"feedback_scope" => "refresh_freshness", "freshness_status" => "stale"}]

      assert RiskContext.context(:validation_refresh, risks) ==
               RiskContext.context(:freshness, risks)

      assert %{"refresh_freshness_statuses" => ["stale"]} = RiskContext.context(:freshness, risks)
    end

    test "all/2 reads a replacement input for the named family" do
      margin = %{
        "type" => "fuel_margin_low",
        "resource_field" => "fuel_margin",
        "fuel_margin" => 1
      }

      assert RiskContext.all([], %{resource_margin: [margin]})["resource_margin_fields"] == [
               "fuel_margin"
             ]

      assert RiskContext.all([margin]) == RiskContext.all([], %{resource_margin: [margin]})
    end
  end

  describe "risk kinds" do
    test "station calendar pressure excludes expired reservations" do
      reserved = %{"type" => "ground_station_reserved"}
      expired = Map.put(reserved, "station_reservation_expiration_status", "expired")

      assert RiskKinds.count(:station_calendar, [reserved, expired]) == 1
      assert RiskKinds.count(:station_reservation_expiration, [reserved, expired]) == 1
    end

    test "contact allocation pressure is not a reservation conflict" do
      gap = %{"type" => "downlink_completion_gap", "feedback_scope" => "contact_allocation"}
      conflict = Map.put(gap, "station_reservation_match_status", " Conflict ")
      owner = Map.put(gap, "station_reservation_match_status", :owner_matched)

      assert RiskKinds.count(:station_reservation_conflict, [gap, conflict, owner]) == 1
      assert RiskKinds.count(:contact_allocation, [gap, conflict, owner]) == 2
    end

    test "operational readiness pressure leaves out the specialised readiness gates" do
      plain = %{"type" => "operational_readiness_pressure"}
      training = Map.put(plain, "readiness_gate_id", "operator_training")
      imports = Map.put(plain, "import_blocked", true)
      counted = Map.put(plain, "import_readiness_row_count", 2)

      assert RiskKinds.count(:operational_readiness, [plain, training, imports, counted]) == 1
      assert RiskKinds.count(:operator_training, [plain, training, imports, counted]) == 1
      assert RiskKinds.count(:import_readiness, [plain, training, imports, counted]) == 2
    end

    test "kinds that are only a risk type, and the kind that never matches" do
      assert RiskKinds.match?(:command_window, %{"type" => "command_window_pressure"})
      refute RiskKinds.match?(:command_window, %{"type" => "other"})
      assert RiskKinds.count(:timeline, [%{"type" => "timeline_integrity_issue"}]) == 0
    end
  end

  describe "risk rows" do
    test "a family yields rows only when its provenance summary has pressure" do
      assert [row] =
               Risk.rows(:candidate_diff, %{
                 "branch_local_diff_pressure" => true,
                 "new_candidate_count" => 2,
                 "contract" => "candidate_diff_report.v1"
               })

      assert %{
               "type" => "candidate_diff_pressure",
               "severity" => "medium",
               "new_candidate_count" => 2
             } = row

      assert row["feedback_source"] == "candidate_source.candidate_diff_replay_summary"
      assert Risk.rows(:candidate_diff, %{"new_candidate_count" => 2}) == []
      assert Risk.rows(:candidate_diff, nil) == []
    end

    test "the headline status of a refresh budget comes from its counts" do
      summary = %{
        "invalid_candidate_limit_policy_count" => 1,
        "kept_candidate_ids" => ["b", "a"]
      }

      assert [
               %{
                 "candidate_limit_status" => "invalid",
                 "severity" => "high",
                 "kept_candidate_ids" => ["a", "b"]
               }
             ] =
               Risk.rows(:refresh_budget, summary)
    end

    test "a candidate source gets the rows of the families its events do not cover" do
      source = %{
        "scope" => "branch",
        "candidate_refresh_request_source_report_summary" => %{}
      }

      assert Risk.indicators(source, []) == []
      assert Risk.indicators(%{"scope" => "other"}, []) == []
      assert :contact_allocation in Risk.families()
    end
  end

  describe "event indicators" do
    test "an event type is looked up in the table" do
      event = %{
        "type" => "provider_reservation_request_pressure",
        "contact_id" => "c1",
        "station_reservation_id" => "r1"
      }

      assert [indicator] = EventRiskIndicator.indicators(event)

      assert %{
               "type" => "provider_reservation_request_review",
               "severity" => "high",
               "contact_id" => "c1"
             } =
               indicator

      assert indicator["reason"] =~ "contact c1"
      assert EventRiskIndicator.indicators(%{"type" => "unknown"}) == []
    end

    test "severity follows blocked readiness values" do
      blocked = %{"type" => "quality_gate_pressure", "gate_status" => "blocked"}
      review = %{"type" => "quality_gate_pressure", "gate_status" => "review_required"}

      assert [%{"severity" => "high"}] = EventRiskIndicator.indicators(blocked)
      assert [%{"severity" => "medium"}] = EventRiskIndicator.indicators(review)
    end

    test "a degraded spacecraft adds a row per activity-type constraint" do
      event = %{
        "type" => "degraded_spacecraft",
        "spacecraft_id" => "sc1",
        "incompatible_activity_types" => ["a", "b"],
        "derivation_reasons" => ["projected_activity_type_suppressed_by_resource_summary"]
      }

      assert [
               %{"type" => "spacecraft_degraded"},
               %{"type" => "activity_type_suppressed_by_resource_summary", "reason" => reason}
             ] =
               EventRiskIndicator.indicators(event)

      assert reason == "resource projection for sc1 constrains activity types a, b"
    end

    test "resource field names key the indicator" do
      event = %{
        "type" => "resource_margin_pressure",
        "resource_field" => "fuel_margin",
        "fuel_margin" => 3,
        "fuel_margin_threshold" => 5,
        "spacecraft_id" => "sc1"
      }

      assert [
               %{
                 "type" => "fuel_margin_low",
                 "value" => 3,
                 "resource_margin_field_value" => %{
                   "field" => "fuel_margin",
                   "value" => 3,
                   "threshold" => 5
                 }
               }
             ] =
               EventRiskIndicator.indicators(event)
    end
  end
end
