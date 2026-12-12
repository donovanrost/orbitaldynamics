defmodule Orbital.Assurance.ModelValidation.TolerancePolicy do
  @moduledoc false

  def build do
    %{
      "schema_contract" => "validation_tolerance_policy.v1",
      "comparison_model" => %{
        "numeric_scalars" =>
          "absolute error must be less than or equal to the fixture field tolerance",
        "numeric_vectors" =>
          "maximum component-wise absolute error must be less than or equal to the fixture field tolerance",
        "non_numeric_values" => "exact equality is required"
      },
      "event_timing" => %{
        "current_policy" => "sampled_state_bracketed_root_refinement",
        "event_time_tolerance_s" =>
          "solved boundaries record their final bracket on the Hermite or dense trajectory",
        "confidence" =>
          "bounded_root_in_interpolated_state for each solved boundary; clipped endpoints retain cadence-based bounds",
        "limit" =>
          "root brackets bound numerical placement on the trajectory interpolant; discovery remains limited by sample cadence"
      },
      "artifact_regressions" => %{
        "scope" => "schema and public-surface stability checks for checked-in artifacts",
        "limit" => "not an external physics or operations truth model"
      },
      "validation_levels" => %{
        "assumption_declared" =>
          "assumption or environment capability is documented but not validated against a reference",
        "artifact_contract" =>
          "artifact structure and stable public fields are regression-tested",
        "educational" =>
          "suitable for examples and internal demonstrations inside the stated covered regime",
        "analysis" => "suitable for early trade studies inside stated assumptions and tolerances",
        "validated" =>
          "external reference-tool or operational evidence within the record's exact covered regime and declared tolerances"
      }
    }
  end
end
