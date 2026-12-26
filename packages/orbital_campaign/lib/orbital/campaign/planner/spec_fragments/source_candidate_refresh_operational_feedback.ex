defmodule Orbital.Campaign.Planner.SpecFragments.SourceCandidateRefreshOperationalFeedback do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :blur_score, map_of(number(min: 0.0, max: 1.0))
  field :cloud_cover_fraction, map_of(number(min: 0.0, max: 1.0))
  field :command_success_rate, map_of(number(min: 0.0, max: 1.0))
  field :contact_success_rate, map_of(number(min: 0.0, max: 1.0))

  field :downlink_demand_context, :json_term,
    schema: %{
      "additionalProperties" => %{"additionalProperties" => true, "type" => "object"},
      "type" => "object"
    }

  field :downlink_demand_mb, map_of(number(min: 0.0))
  field :downlink_demand_sources, map_of(list_of(:string))
  field :image_quality_score, map_of(number(min: 0.0, max: 1.0))
  field :image_quality_source, map_of(:string)
  field :image_quality_status, map_of(:string)

  field :maneuver_execution_uncertainty, :json_term,
    schema: %{
      "additionalProperties" => %{"additionalProperties" => true, "type" => "object"},
      "type" => "object"
    }

  field :maneuver_success_rate, map_of(number(min: 0.0, max: 1.0))
  field :observation_success_rate, map_of(number(min: 0.0, max: 1.0))
  field :provenance, :map, schema: %{"additionalProperties" => true}

  field :realized_activities,
        list_of(:map),
        schema: %{"description" => "Original feedback evidence, including rejected input."}

  field :resource_availability_overrides, :json_term,
    schema: %{
      "additionalProperties" => %{"additionalProperties" => true, "type" => "object"},
      "type" => "object"
    }

  field :resource_margin_overrides, :json_term,
    schema: %{
      "additionalProperties" => %{"additionalProperties" => true, "type" => "object"},
      "type" => "object"
    }

  field :station_throughput_factor, map_of(number(min: 0.0, max: 1.0))
  field :target_priority_overrides, map_of(number(min: 0.0))
  field :trust_boundary, :string
end
