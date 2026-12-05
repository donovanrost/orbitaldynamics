#!/usr/bin/env python3 -I
"""D4 item 2: move the timeline preservation review-row builders below the review layer.

OperatorReview.TimelinePreservation keeps the two package builders and delegates every row
function to CampaignEvidence.Families.TimelinePreservation.Rows.
"""
import re, pathlib
root = pathlib.Path(__file__).resolve().parents[3] / "packages/orbital_dynamics/lib/orbital_dynamics"
src = (root / "operator_review/timeline_preservation.ex").read_text()

head_old = '''defmodule OrbitalDynamics.OperatorReview.TimelinePreservation do
  @moduledoc false

  import OrbitalDynamics.OperatorReview.RowSupport,
    only: [build_package: 4, compact_map: 1, review_id: 1, stringify_keys: 1]

  def report_package(report) do
    {rows, source_artifact_id, provenance} = report_package_input(report)

    build_package(rows, "timeline_preservation_report.v1", source_artifact_id, provenance)
  end

  def status_package(status) do
    {rows, source_artifact_id, provenance} = status_package_input(status)

    build_package(rows, "timeline_preservation_status.v1", source_artifact_id, provenance)
  end

'''
assert src.startswith(head_old)
body = src[len(head_old):]
new_head = '''defmodule OrbitalDynamics.CampaignEvidence.Families.TimelinePreservation.Rows do
  @moduledoc """
  The timeline preservation review rows (`review_type` `timeline_preservation_review`) of a
  preservation report, a preservation status and a candidate refresh artifact.

  Pure row builders: operator review wraps them into packages, and the preservation provenance
  stage reads them directly, so nothing in the evidence group depends on operator review.
  """

  alias Orbital.Artifact.Encoding

  import Encoding, only: [compact_map: 1, stringify_keys: 1]

  @doc "A review row id from its parts (empty parts dropped, joined with `:`)."
  def review_id(parts) do
    parts
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.join(":")
  end

'''
(root / "campaign_evidence/families/timeline_preservation/rows.ex").write_text(new_head + body)

shim = '''defmodule OrbitalDynamics.OperatorReview.TimelinePreservation do
  @moduledoc false

  import OrbitalDynamics.OperatorReview.RowSupport, only: [build_package: 4]

  alias OrbitalDynamics.CampaignEvidence.Families.TimelinePreservation.Rows

  defdelegate candidate_refresh_rows(artifact), to: Rows
  defdelegate report_rows(report), to: Rows
  defdelegate status_rows(status, source), to: Rows
  defdelegate source_report_rows(reports, source), to: Rows
  defdelegate source_status_rows(statuses, source), to: Rows

  def report_package(report) do
    {rows, source_artifact_id, provenance} = Rows.report_package_input(report)

    build_package(rows, "timeline_preservation_report.v1", source_artifact_id, provenance)
  end

  def status_package(status) do
    {rows, source_artifact_id, provenance} = Rows.status_package_input(status)

    build_package(rows, "timeline_preservation_status.v1", source_artifact_id, provenance)
  end
end
'''
(root / "operator_review/timeline_preservation.ex").write_text(shim)
