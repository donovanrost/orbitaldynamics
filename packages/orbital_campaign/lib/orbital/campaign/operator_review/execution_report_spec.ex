defmodule Orbital.Campaign.OperatorReview.ExecutionReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "execution_report.v1",
    family: "execution_report",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field :study_id, :stable_id, required: true

  field :status,
        enum({Orbital.Campaign.OperatorReview.ExecutionReportSpec.Checks, :statuses, []}),
        required: true

  field :execution_mode, :string, required: true
  field :scenario_count, :integer, required: true, min: 0
  field :completed_scenario_count, :integer, required: true, min: 0
  field :failed_scenario_count, :integer, required: true, min: 0
  field :event_result_count, :integer, required: true, min: 0

  field :failed_scenarios, list_of(:object), required: true do
    field :scenario_id, :stable_id, required: true
    field :stage, :string, required: true
    field :error, :json_term, required: true
  end

  field :assumptions, :map, required: true
  field :run_id, :stable_id
  field :backend, :string
  field :node, :string

  field :model_limits,
        list_of(
          enum(
            {Orbital.Studies.ResultSet.ExecutionReport, :execution_report_model_limit_values, []}
          )
        )

  field :batch_propagation, :boolean
  field :task_chunk_size, :integer

  field :timeout, :json_term,
    schema: %{"oneOf" => [%{"type" => "number"}, %{"type" => "string"}, %{"type" => "null"}]}

  field :effective_task_concurrency, :integer
  field :task_supervisor_node, :string

  field :task_supervisor_nodes, :json_term,
    schema: %{
      "oneOf" => [%{"items" => %{"type" => "string"}, "type" => "array"}, %{"type" => "null"}]
    }

  field :execution_plan, :map
  field :phase_timings_ms, :map
  field :node_distribution, :map

  def semantic_checks(artifact, path),
    do:
      Orbital.Campaign.OperatorReview.ExecutionReportSpec.Checks.validate_semantics(
        [],
        path,
        artifact
      )
end
