#!/usr/bin/env python3
"""P5j step 1: move the 2-4 copy feedback helpers into PressureSupport; drop the timeline_diff wrappers."""
import re, os
D = 'packages/orbital_replanning_evidence/lib/orbital/replanning_evidence/'

def drop_defp(src, name):
    m = re.search(r'\n  defp %s\(.*?\n  end\n' % name, src, re.S)
    assert m, name
    return src[:m.start()] + src[m.end():]

def add_import(src, name):
    m = re.search(r'(import Orbital\.ReplanningEvidence\.PressureSupport,\s*only: \[)([^\]]*)\]', src)
    assert m
    items = m.group(2) + ', ' + name
    return src[:m.start()] + m.group(1) + items + ']' + src[m.end():]

for f in ['maneuver_review_operational_feedback', 'command_window_operational_feedback',
          'realized_feedback_pressure_events', 'operational_timeline_pressure_events']:
    p = D + f + '.ex'; s = open(p).read()
    s = drop_defp(s, 'put_feedback_weight_fields'); s = add_import(s, 'put_feedback_weight_fields: 2')
    if 'put_observation_quality_feedback_fields' in s.split('defp put_observation')[0] or 'defp put_observation_quality_feedback_fields' in s:
        s = drop_defp(s, 'put_observation_quality_feedback_fields')
        s = add_import(s, 'put_observation_quality_feedback_fields: 2')
        s = re.sub(r'\n  alias Orbital\.ReplanningEvidence\.ObservationQualityValues\n', '\n', s)
    open(p, 'w').write(s)

for f in ['derived_timeline_pressure_branches', 'operator_review_pressure_branches', 'scheduler_handoff_direct_pressure_branches']:
    p = D + f + '.ex'; s = open(p).read()
    s = re.sub(r'\n  defp timeline_diff_pressure_branch\(.*?\n  end\n', '\n', s, flags=re.S, count=1)
    s = re.sub(r'(?<![.\w])timeline_diff_pressure_branch\(', 'TimelineDiffPressureEvents.pressure_branch(', s)
    open(p, 'w').write(s)

p = D + 'timeline_diff_pressure_events.ex'; s = open(p).read()
s = s.replace('def pressure_branch(row, source_path, index, policy) do', 'def pressure_branch(row, source_path, index, policy \\\\ %{}) do')
open(p, 'w').write(s)

p = D + 'pressure_support.ex'; s = open(p).read()
s = s.replace('  alias Orbital.CampaignEvidence.Feedback.TrustBoundaries\n', '  alias Orbital.CampaignEvidence.Feedback.TrustBoundaries\n  alias Orbital.ReplanningEvidence.ObservationQualityValues\n')
s = s.rstrip()[:-3].rstrip() + '''

  @feedback_weight_fields [
    "feedback_weight",
    "feedback_weight_source",
    "feedback_sample_weight",
    "feedback_sample_weight_source",
    "sample_weight",
    "sample_weight_source",
    "confidence_weight",
    "confidence_weight_source"
  ]

  @doc "Puts the feedback weight fields `source` carries onto `event`."
  @spec put_feedback_weight_fields(map(), map()) :: map()
  def put_feedback_weight_fields(event, source) do
    Enum.reduce(@feedback_weight_fields, event, fn field, acc ->
      put_if_present(acc, field, source[field])
    end)
  end

  @doc "Puts the observation image-quality fields of `source` onto `event`."
  @spec put_observation_quality_feedback_fields(map(), map()) :: map()
  def put_observation_quality_feedback_fields(event, source) do
    event
    |> put_if_present("image_quality_score", ObservationQualityValues.image_quality_score(source))
    |> put_if_present("image_quality_status", ObservationQualityValues.image_quality_status(source))
    |> put_if_present("image_quality_source", ObservationQualityValues.image_quality_source(source))
    |> put_if_present("cloud_cover_fraction", ObservationQualityValues.cloud_cover_fraction(source))
    |> put_if_present("blur_score", ObservationQualityValues.blur_score(source))
  end
end
'''
open(p, 'w').write(s)
