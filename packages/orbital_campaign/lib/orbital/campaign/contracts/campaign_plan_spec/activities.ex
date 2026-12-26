defmodule Orbital.Campaign.Contracts.CampaignPlanSpec.Activities do
  @moduledoc false

  use Orbital.Artifact.Spec,
    fragment: true,
    schema_keywords: [
      {"allOf",
       [
         %{
           "if" => %{
             "properties" => %{"type" => %{"const" => "downlink"}},
             "required" => ["type"]
           },
           "then" => %{
             "properties" => %{"direction" => %{"const" => "downlink"}},
             "required" => ["ground_station_id", "direction"]
           }
         },
         %{
           "if" => %{"properties" => %{"type" => %{"const" => "command"}}, "required" => ["type"]},
           "then" => %{
             "properties" => %{"direction" => %{"const" => "command"}},
             "required" => ["ground_station_id", "direction"]
           }
         },
         %{
           "if" => %{
             "properties" => %{"type" => %{"const" => "tracking"}},
             "required" => ["type"]
           },
           "then" => %{
             "properties" => %{"direction" => %{"const" => "tracking"}},
             "required" => ["ground_station_id", "direction"]
           }
         },
         %{
           "if" => %{
             "properties" => %{"type" => %{"const" => "health_check"}},
             "required" => ["type"]
           },
           "then" => %{
             "properties" => %{"direction" => %{"const" => "health_check"}},
             "required" => ["ground_station_id", "direction"]
           }
         },
         %{
           "if" => %{"properties" => %{"type" => %{"const" => "observe"}}, "required" => ["type"]},
           "then" => %{
             "properties" => %{
               "scheduler_handoff" => %{
                 "properties" => %{"activity_type" => %{"const" => "observation"}}
               }
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{"type" => %{"const" => "downlink"}},
             "required" => ["type"]
           },
           "then" => %{
             "properties" => %{
               "scheduler_handoff" => %{
                 "properties" => %{"activity_type" => %{"const" => "contact"}}
               }
             }
           }
         },
         %{
           "if" => %{"properties" => %{"type" => %{"const" => "command"}}, "required" => ["type"]},
           "then" => %{
             "properties" => %{
               "scheduler_handoff" => %{
                 "properties" => %{"activity_type" => %{"const" => "command"}}
               }
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{"type" => %{"const" => "tracking"}},
             "required" => ["type"]
           },
           "then" => %{
             "properties" => %{
               "scheduler_handoff" => %{
                 "properties" => %{"activity_type" => %{"const" => "contact"}}
               }
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{"type" => %{"const" => "health_check"}},
             "required" => ["type"]
           },
           "then" => %{
             "properties" => %{
               "scheduler_handoff" => %{
                 "properties" => %{"activity_type" => %{"const" => "contact"}}
               }
             }
           }
         },
         %{
           "if" => %{"properties" => %{"type" => %{"const" => "observe"}}, "required" => ["type"]},
           "then" => %{
             "properties" => %{
               "source_window" => %{
                 "properties" => %{"type" => %{"const" => "target_visibility"}},
                 "required" => ["type"]
               }
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{"type" => %{"const" => "downlink"}},
             "required" => ["type"]
           },
           "then" => %{
             "properties" => %{
               "source_window" => %{
                 "properties" => %{"type" => %{"const" => "ground_station_access"}},
                 "required" => ["type"]
               }
             }
           }
         },
         %{
           "if" => %{"properties" => %{"type" => %{"const" => "command"}}, "required" => ["type"]},
           "then" => %{
             "properties" => %{
               "source_window" => %{
                 "properties" => %{"type" => %{"const" => "ground_station_access"}},
                 "required" => ["type"]
               }
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{"type" => %{"const" => "tracking"}},
             "required" => ["type"]
           },
           "then" => %{
             "properties" => %{
               "source_window" => %{
                 "properties" => %{"type" => %{"const" => "ground_station_access"}},
                 "required" => ["type"]
               }
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{"type" => %{"const" => "health_check"}},
             "required" => ["type"]
           },
           "then" => %{
             "properties" => %{
               "source_window" => %{
                 "properties" => %{"type" => %{"const" => "ground_station_access"}},
                 "required" => ["type"]
               }
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{"type" => %{"const" => "downlink"}},
             "required" => ["type"]
           },
           "then" => %{
             "properties" => %{
               "scheduler_handoff" => %{
                 "properties" => %{"schema_contract" => %{"const" => "proposed_contact.v2"}},
                 "required" => ["schema_contract"]
               }
             }
           }
         },
         %{
           "if" => %{"properties" => %{"type" => %{"const" => "command"}}, "required" => ["type"]},
           "then" => %{
             "properties" => %{
               "scheduler_handoff" => %{
                 "properties" => %{"schema_contract" => %{"const" => "proposed_contact.v2"}},
                 "required" => ["schema_contract"]
               }
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{"type" => %{"const" => "tracking"}},
             "required" => ["type"]
           },
           "then" => %{
             "properties" => %{
               "scheduler_handoff" => %{
                 "properties" => %{"schema_contract" => %{"const" => "proposed_contact.v2"}},
                 "required" => ["schema_contract"]
               }
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{"type" => %{"const" => "health_check"}},
             "required" => ["type"]
           },
           "then" => %{
             "properties" => %{
               "scheduler_handoff" => %{
                 "properties" => %{"schema_contract" => %{"const" => "proposed_contact.v2"}},
                 "required" => ["schema_contract"]
               }
             }
           }
         }
       ]}
    ]

  field :id, :stable_id, required: true
  field :type, :string, required: true, pattern: Orbital.Artifact.Patterns.nonblank(), min: 1
  field :scenario_id, :stable_id, required: true
  field :starts_at_s, :number, required: true
  field :ends_at_s, :number, required: true
  field :duration_s, :number, required: true, min: 0.0
  field :score, :number, required: true
  field :score_terms, map_of(:number), required: true
  field :source_window_id, :stable_id, required: true

  field :source_window, nested(Orbital.Campaign.Contracts.CampaignPlanSpec.SourceWindow),
    required: true

  field :scheduler_handoff, :object, required: true do
    field :external_id, :stable_id, required: true

    field :activity_type, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.nonblank(),
      min: 1
  end

  field :activity_context, nested(Orbital.Campaign.Contracts.CampaignPlanSpec.ActivityContext)
  field :blur_score, :number, min: 0.0, max: 1.0
  field :cloud_cover_fraction, :number, min: 0.0, max: 1.0
  field :collection_id, :stable_id
  field :collection_latency_objective_count, :integer, min: 0
  field :collection_latency_objective_ids, list_of(:stable_id)
  field :collection_latency_objective_source, :string
  field :collection_latency_objective_types, list_of(:string)
  field :direction, enum(["downlink", "uplink", "command", "tracking", "health_check"])
  field :eclipse_overlap_fraction, :number, min: 0.0, max: 1.0
  field :eclipse_overlap_s, :number
  field :estimated_throughput_mb, :number
  field :ground_station_id, :stable_id
  field :image_quality_score, :number, min: 0.0, max: 1.0
  field :image_quality_source, :string
  field :image_quality_status, :string
  field :instrument_id, :stable_id
  field :lighting_condition, :string
  field :lighting_condition_detail, :string
  field :lighting_condition_model, :string
  field :lighting_confidence, :json_term, schema: %{"type" => ["number", "string"]}
  field :lighting_detail_model, :string
  field :max_latency_s, :number, min: 0
  field :observation_objective_count, :integer, min: 0
  field :observation_objective_ids, list_of(:stable_id)
  field :observation_objective_source, :string
  field :observation_objective_types, list_of(:string)
  field :payload_id, :stable_id
  field :product_ids, list_of(:stable_id)
  field :required_downlink_mb, :number, min: 0
  field :required_observations, :number, min: 0
  field :schedule_conflict_status, :string
  field :schema_contract, :string, const: "candidate_activity.v2"
  field :source_target, :map, schema: %{"additionalProperties" => true}
  field :source_target_id, :stable_id
  field :spacecraft_id, :stable_id
  field :station_availability, :string
  field :station_calendar_directions, list_of(:string)
  field :station_contention_status, :string
  field :station_reservation_expires_at_s, :number
  field :station_reservation_id, :stable_id
  field :station_reservation_status, :string
  field :station_reserved_by, :string
  field :target_id, :stable_id
  field :target_latitude_deg, :number
  field :target_longitude_deg, :number
  field :target_minimum_elevation_deg, :number
  field :target_priority, :number
  field :target_priority_objective_ids, list_of(:stable_id)
  field :target_priority_objective_type, :string
  field :target_priority_source, :string
  field :throughput_model, :map, schema: %{"additionalProperties" => true}
end
