defmodule OrbitalDynamics.CampaignPlanner.ManeuverReviewExecutionUncertainty do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ScalarValues

  alias Orbital.Artifact.Encoding

  def feedback(rows, opts) when is_list(opts) do
    realized_feedback_activity_id = Keyword.fetch!(opts, :realized_feedback_activity_id)
    operational_feedback_key? = Keyword.fetch!(opts, :operational_feedback_key?)

    rows
    |> Enum.map(fn row ->
      {realized_feedback_activity_id.(row), entry(row)}
    end)
    |> Enum.filter(fn {activity_id, entry} ->
      operational_feedback_key?.(activity_id) and entry != %{}
    end)
    |> Enum.group_by(fn {activity_id, _entry} -> activity_id end, fn {_activity_id, entry} ->
      entry
    end)
    |> Map.new(fn {activity_id, entries} ->
      {activity_id, Enum.max_by(entries, &entry_rank/1)}
    end)
  end

  def entry(row) do
    raw_uncertainty =
      case Map.get(row, "execution_uncertainty") do
        %{} = uncertainty -> Encoding.stringify_keys(uncertainty)
        _uncertainty -> nil
      end

    delta_v_3sigma_km_s =
      numeric_triplet_or_nil(row["delta_v_3sigma_km_s"]) ||
        numeric_triplet_or_nil(raw_uncertainty && raw_uncertainty["delta_v_3sigma_km_s"])

    entry =
      %{
        "execution_uncertainty_status" =>
          row["execution_uncertainty_status"] ||
            if(is_map(raw_uncertainty), do: "declared"),
        "execution_uncertainty" => raw_uncertainty,
        "timing_3sigma_s" =>
          ScalarValues.numeric_or_nil(row["timing_3sigma_s"]) ||
            ScalarValues.numeric_or_nil(raw_uncertainty && raw_uncertainty["timing_3sigma_s"]),
        "delta_v_3sigma_km_s" => delta_v_3sigma_km_s,
        "delta_v_3sigma_magnitude_km_s" =>
          ScalarValues.numeric_or_nil(row["delta_v_3sigma_magnitude_km_s"]) ||
            ScalarValues.numeric_or_nil(
              raw_uncertainty && raw_uncertainty["delta_v_3sigma_magnitude_km_s"]
            ) ||
            vector_magnitude_or_nil(delta_v_3sigma_km_s),
        "execution_uncertainty_source" =>
          row["execution_uncertainty_source"] ||
            (raw_uncertainty && (raw_uncertainty["source"] || raw_uncertainty["model"]))
      }
      |> Encoding.compact_map()

    case entry do
      %{"execution_uncertainty_status" => status} when status in ["declared", "missing"] ->
        entry

      _entry ->
        %{}
    end
  end

  def status_count(rows, status) do
    count =
      Enum.count(rows, fn row ->
        row
        |> entry()
        |> Map.get("execution_uncertainty_status")
        |> Kernel.==(status)
      end)

    if count > 0, do: count
  end

  defp entry_rank(entry) do
    {
      if(entry["execution_uncertainty_status"] == "missing", do: 1, else: 0),
      entry["timing_3sigma_s"] || -1.0,
      entry["delta_v_3sigma_magnitude_km_s"] || -1.0,
      entry["execution_uncertainty_source"] || ""
    }
  end

  defp numeric_triplet_or_nil(values) when is_list(values) and length(values) == 3 do
    triplet = Enum.map(values, &ScalarValues.numeric_or_nil/1)

    if Enum.all?(triplet, &is_number/1), do: triplet, else: nil
  end

  defp numeric_triplet_or_nil(_values), do: nil

  defp vector_magnitude_or_nil(values) when is_list(values) do
    if Enum.all?(values, &is_number/1) do
      values
      |> Enum.reduce(0.0, fn value, sum -> sum + value * value end)
      |> :math.sqrt()
    end
  end

  defp vector_magnitude_or_nil(_values), do: nil
end
