defmodule OrbitalDynamics.CampaignPlanner.OperationalFeedbackInputValidation do
  @moduledoc false

  alias Orbital.Artifact.Encoding
  alias OrbitalDynamics.CampaignEvidence.Feedback.Validation
  alias OrbitalDynamics.CampaignPlanner.FeedbackNumericValues

  @quality_fields ~w(image_quality_score product_quality_score cloud_cover_fraction cloud_fraction
                     cloud_cover blur_score image_blur_score sharpness_loss_fraction)

  @unit_interval_paths Enum.map(
                         ~w(contact_success_factor observation_success_factor command_success_factor
                            maneuver_success_factor completed_fraction image_quality_score
                            product_quality_score quality_score cloud_cover_fraction cloud_fraction
                            cloud_cover blur_score image_blur_score sharpness_loss_fraction),
                         &[&1]
                       ) ++
                         Enum.map(
                           ["image_quality_score", "product_quality_score", "score"] ++
                             Enum.drop(@quality_fields, 2),
                           &["quality", &1]
                         ) ++
                         Enum.map(
                           ["image_quality_score", "product_quality_score", "quality_score"] ++
                             Enum.drop(@quality_fields, 2),
                           &["metadata", &1]
                         )

  @weight_evidence_sources ~w(source_feedback source_operational_timeline source_command_window
                              source_maneuver_review)

  def replay_sections(rows) do
    rows
    |> Enum.map(&Encoding.stringify_keys/1)
    |> Enum.flat_map(&replay_row_sections/1)
  end

  def put_sections(source, invalid_sections) do
    invalid_sections =
      (Map.get(source, "invalid_operational_feedback_sections", []) ++ invalid_sections)
      |> Enum.uniq()

    source_operational_feedback =
      source
      |> Map.get("source_operational_feedback", %{})
      |> Map.merge(%{"invalid_feedback_sections" => invalid_sections})

    source
    |> Map.put(
      "input_keys",
      (Map.get(source, "input_keys", []) ++ ["invalid_operational_feedback_input"])
      |> Enum.uniq()
    )
    |> Map.put("invalid_operational_feedback_input", true)
    |> Map.put(
      "invalid_operational_feedback_input_reason",
      "operational_feedback_sections_invalid"
    )
    |> Map.put("invalid_operational_feedback_sections", invalid_sections)
    |> Map.put("source_operational_feedback", source_operational_feedback)
  end

  def feedback_weight_evidence(row) do
    row = Encoding.stringify_keys(row)

    source =
      Enum.find_value(@weight_evidence_sources, fn field ->
        case Map.get(row, field) do
          %{} = source -> Encoding.stringify_keys(source)
          _source -> nil
        end
      end)

    Map.merge(row, source || %{})
  end

  def operator_review_invalid_unit_interval_sections(rows) do
    rows
    |> Enum.map(&feedback_weight_evidence/1)
    |> Enum.with_index(1)
    |> Enum.flat_map(fn {row, row_index} ->
      row
      |> operator_review_unit_interval_values()
      |> Enum.flat_map(&operator_review_unit_interval_section(&1, row, row_index))
    end)
    |> Enum.uniq()
  end

  defp replay_row_sections(row) do
    feedback = Map.get(row, "source_operational_feedback")
    context = replay_row_context(row)

    case feedback do
      %{} = feedback ->
        feedback |> replay_source_sections() |> Enum.map(&Map.merge(&1, context))

      feedback ->
        [Map.merge(invalid_shape_section(feedback), context)]
    end
  end

  defp invalid_shape_section(shape) do
    %{
      "field" => "source_operational_feedback",
      "reason" => "strategy_operational_feedback_must_be_object",
      "invalid_feedback_shape" => Encoding.stringify_keys(shape)
    }
  end

  defp replay_source_sections(feedback) do
    feedback = Encoding.stringify_keys(feedback)

    wrapped_sections =
      feedback
      |> Map.get("invalid_feedback_sections", [])
      |> List.wrap()
      |> Enum.filter(&is_map/1)
      |> Enum.map(&Encoding.stringify_keys/1)

    wrapped_shape_sections =
      case Map.get(feedback, "invalid_feedback_shape") do
        nil -> []
        shape -> [invalid_shape_section(shape)]
      end

    Enum.uniq(
      wrapped_sections ++
        wrapped_shape_sections ++ Validation.feedback_sections(feedback, :planner)
    )
  end

  defp replay_row_context(row) do
    %{
      "row_id" => row["id"] || row["source_review_row_id"],
      "source_review_row_id" => row["source_review_row_id"],
      "review_type" => row["review_type"],
      "source_review_type" => row["source_review_type"],
      "action" => row["action"] || row["required_operator_action"],
      "import_action" => row["import_action"]
    }
    |> Enum.reject(fn {_key, value} -> value in [nil, "", [], %{}] end)
    |> Map.new()
  end

  defp operator_review_unit_interval_section({field, value}, row, row_index) do
    case FeedbackNumericValues.unit_interval_number_status(value) do
      {:ok, _value} ->
        []

      :missing ->
        []

      {:invalid_number, number} ->
        [
          invalid_unit_interval_section(
            row,
            row_index,
            field,
            "value_must_be_between_0_and_1",
            "invalid_feedback_value",
            number
          )
        ]

      {:invalid_shape, shape} ->
        [
          invalid_unit_interval_section(
            row,
            row_index,
            field,
            "entry_must_be_unit_interval_number",
            "invalid_feedback_shape",
            Encoding.stringify_keys(shape)
          )
        ]
    end
  end

  defp invalid_unit_interval_section(row, row_index, field, reason, invalid_key, invalid_value) do
    Encoding.compact_map(%{
      "field" => "operator_review.rows.#{field}",
      "reason" => reason,
      invalid_key => invalid_value,
      "row_id" => row["id"] || row["activity_id"] || row["timeline_id"],
      "row_index" => row_index
    })
  end

  defp operator_review_unit_interval_values(row) do
    @unit_interval_paths
    |> Enum.map(&{Enum.join(&1, "."), get_in(row, &1)})
    |> Enum.reject(fn {_field, value} -> value in [nil, ""] end)
  end
end
