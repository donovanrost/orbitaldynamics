defmodule OrbitalDynamics.CapabilityCatalogEntriesTest do
  @moduledoc """
  The top package's capability catalogue assembles the capability declaration of each package
  module. These assertions were lifted out of the package tests that now live beside the modules
  (P5a, `refactor/scripts/P5a/split_capability.py`).
  """
  use ExUnit.Case, async: true

  alias Orbital.Activity
  alias Orbital.Astro.ForceModels.AtmosphericDrag
  alias Orbital.Astro.FrameTransform
  alias Orbital.Astro.Propagators.J2Drag
  alias Orbital.Contacts.ContactPlanning.ContactAllocation
  alias Orbital.Contacts.GroundNetwork.StationCalendar
  alias Orbital.Link.DownlinkLinkBudget
  alias Orbital.Resources.ResourceProjection
  alias Orbital.Resources.ResourceStateTrace

  @handoff_artifacts ["operator_review_package.v2", "scheduler_handoff_manifest.v2"]

  setup_all do
    {:ok, catalog: OrbitalDynamics.capability_catalog()}
  end

  test "analysis entries are the module declarations", %{catalog: catalog} do
    assert catalog.analysis.force_models.atmospheric_drag == AtmosphericDrag.capabilities()
    assert catalog.analysis.propagators.j2_drag == J2Drag.capabilities()
    assert catalog.analysis.frame_transform == FrameTransform.capabilities()
  end

  test "operations entries are the module declarations", %{catalog: catalog} do
    assert catalog.operations.downlink_link_budget == DownlinkLinkBudget.capabilities()
    assert catalog.operations.resource_state_trace == ResourceStateTrace.capabilities()
    assert catalog.operations.scheduler_handoff == Orbital.Review.HandoffManifest.capabilities()
  end

  test "handoff artifacts are added to station calendar, contact allocation and resource projection",
       %{catalog: catalog} do
    for name <- [:station_calendar, :contact_allocation, :resource_projection] do
      assert catalog.operations[name].handoff_artifacts == @handoff_artifacts
    end

    assert catalog.operations.station_calendar.public_facades ==
             StationCalendar.capabilities().public_facades

    assert catalog.operations.contact_allocation.public_facades ==
             ContactAllocation.capabilities().public_facades

    assert catalog.operations.resource_projection.public_facades == [
             :resource_projection_report,
             :resource_projection_flow_report,
             :resource_projection_flow_summary
           ]

    assert catalog.operations.resource_projection.public_facades ==
             ResourceProjection.capabilities().public_facades
  end

  test "mission plan activity entry is the activity declaration", %{catalog: catalog} do
    assert catalog.planning.mission_plan_activity == Activity.capabilities()
    assert catalog.planning.mission_plan_activity.model == :typed_mission_plan_activity

    assert catalog.planning.mission_plan_activity.precondition_types ==
             Activity.capabilities().precondition_types
  end

  test "the facade module is loaded" do
    assert Code.ensure_loaded?(OrbitalDynamics)
  end

  test "the catalogue artifact validates as capability_catalog.v1" do
    assert {:ok, %{"schema_contract" => "capability_catalog.v1", "status" => "pass"}} =
             OrbitalDynamics.capability_catalog_artifact()
             |> Orbital.Artifact.Catalog.validate()
  end
end
