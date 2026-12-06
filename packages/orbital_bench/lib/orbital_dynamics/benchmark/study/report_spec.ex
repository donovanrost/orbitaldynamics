defmodule OrbitalDynamics.Benchmark.Study.ReportSpec do
  @moduledoc """
  Contract of `study_benchmark.v1` (`OrbitalDynamics.Benchmark.Study.Report`): the timing and
  output-signature results of running one study manifest in several execution modes.

  Shapes are derived; the semantic checks tie each result to the benchmark options and to its
  own output signature.
  """

  use Orbital.Artifact.Spec,
    contract: "study_benchmark.v1",
    family: "study_benchmark",
    version: 1,
    nested_contracts: []

  import Orbital.Artifact.PrimitiveValidation, only: [expect_field_equals: 6]

  schema_version_field()
  field :generated_at, :string, required: true
  field :manifest, :map, required: true

  field :benchmark_options, :object, required: true do
    field :modes, list_of(:string)
    field :propagators, list_of(:string)
    field :task_supervisor_node, :string
    field :max_concurrency, :integer, min: 0
    field :repetitions, :integer, min: 0
    field :max_concurrencies, list_of(integer(min: 0))
    field :monte_carlo_counts, list_of(integer(min: 0))
    field :task_chunk_sizes, list_of(integer(min: 0))
  end

  field :results, list_of(:object), required: true do
    field :id, :string, required: true
    field :backend, :string
    field :execution_mode, :string
    field :mode, :string
    field :propagator, :string
    field :task_supervisor_node, :string
    field :batch_propagation, :boolean
    field :matches_baseline, :boolean

    field :output_signature, :object do
      field :constraints, :list
      field :ranking, list_of(:string)
      field :scenario_ids, list_of(:string)
    end

    field :per_node_trajectory_counts, map_of(integer(min: 0))
    field :runtime_telemetry, :map
    field :effective_task_concurrency, :integer, min: 0
    field :failure_count, :integer, min: 0
    field :max_concurrency, :integer, min: 0
    field :monte_carlo_count, :integer, min: 0
    field :repetition, :integer, min: 0
    field :repetitions, :integer, min: 0
    field :scenario_count, :integer, min: 0
    field :task_chunk_size, :integer, min: 0
    field :trajectory_count, :integer, min: 0
    field :artifact_build_ms, :number, min: 0
    field :duration_ms, :number, min: 0
    field :event_detection_ms, :number, min: 0
    field :overhead_ms, :number, min: 0
    field :overhead_percent, :number, min: 0
    field :propagation_ms, :number, min: 0
    field :scenarios_per_second, :number, min: 0
  end

  schema_contract_field required: false
  field :model_limits, :list

  def semantic_checks(artifact, path) do
    options = artifact["benchmark_options"]
    repetitions = options["repetitions"]
    modes = options["modes"] || []

    artifact["results"]
    |> Enum.with_index()
    |> Enum.reduce([], fn {result, index}, issues ->
      result_path = "#{path}.results[#{index}]"

      issues
      |> expect_field_equals(
        result_path,
        result,
        "scenario_count",
        scenario_count(result["output_signature"]),
        "must equal output_signature scenario_ids count"
      )
      |> expect_field_equals(
        result_path,
        result,
        "trajectory_count",
        trajectory_count(result["per_node_trajectory_counts"]),
        "must equal per_node_trajectory_counts sum"
      )
      |> expect_field_equals(
        result_path,
        result,
        "repetitions",
        repetitions,
        "must equal benchmark_options repetitions"
      )
      |> mode_check(result_path, result, modes)
    end)
  end

  defp trajectory_count(%{} = counts), do: counts |> Map.values() |> Enum.sum()
  defp trajectory_count(_counts), do: nil

  defp scenario_count(%{"scenario_ids" => ids}) when is_list(ids), do: length(ids)
  defp scenario_count(_signature), do: nil

  defp mode_check(issues, path, %{"mode" => mode}, modes) when is_binary(mode) do
    if mode in modes,
      do: issues,
      else: [
        Orbital.Artifact.PrimitiveValidation.error(
          "#{path}.mode",
          "must be one of #{inspect(modes)}"
        )
        | issues
      ]
  end

  defp mode_check(issues, _path, _result, _modes), do: issues
end
