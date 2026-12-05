defmodule Orbital.Evidence.ReferenceFixtureVerification do
  @moduledoc """
  Compares observed values with the curated expected values of one reference fixture and
  builds the `validation_reference_report.v1` of the comparison.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Evidence.ReferenceFixtures

  @doc """
  Verifies `observations` (a map keyed by the fixture's expected fields) against fixture `id`.

  Numbers and numeric vectors are compared within the fixture's per-field tolerance, every
  other value by equality. Returns `:error` for an unknown fixture.
  """
  def verify(id, observations) when is_binary(id) and is_map(observations) do
    with {:ok, fixture} <- ReferenceFixtures.fetch(id) do
      observations = Encoding.stringify_keys(observations, keys_only: true)

      checks =
        fixture
        |> Map.fetch!("expected")
        |> Enum.map(fn {field, expected} ->
          tolerance = get_in(fixture, ["tolerances", field]) || 0.0
          observed = Map.get(observations, field)
          verify_field(field, expected, observed, tolerance)
        end)
        |> Enum.sort_by(& &1["field"])

      status =
        if Enum.all?(checks, &(&1["status"] == "pass")) do
          "pass"
        else
          "fail"
        end

      {:ok,
       %{
         "schema_contract" => "validation_reference_report.v1",
         "fixture_id" => id,
         "model_id" => fixture["model_id"],
         "validation_level" => fixture["validation_level"],
         "status" => status,
         "status_counts" => count_rows_by_value(checks, "status"),
         "checks" => checks
       }}
    end
  end

  def verify(_id, _observations), do: {:error, {:invalid_field, "observations"}}

  defp verify_field(field, expected, observed, tolerance) when is_number(expected) do
    if is_number(observed) do
      error = abs(observed - expected)

      %{
        "field" => field,
        "status" => if(error <= tolerance, do: "pass", else: "fail"),
        "expected" => expected,
        "observed" => observed,
        "error" => error,
        "tolerance" => tolerance
      }
    else
      missing_field(field, expected, observed, tolerance)
    end
  end

  defp verify_field(field, expected, observed, tolerance) when is_list(expected) do
    if numeric_vector?(expected) and numeric_vector?(observed) and
         length(expected) == length(observed) do
      error =
        expected
        |> Enum.zip(observed)
        |> Enum.map(fn {expected_value, observed_value} ->
          abs(observed_value - expected_value)
        end)
        |> Enum.max(fn -> 0.0 end)

      %{
        "field" => field,
        "status" => if(error <= tolerance, do: "pass", else: "fail"),
        "expected" => expected,
        "observed" => observed,
        "max_abs_error" => error,
        "tolerance" => tolerance
      }
    else
      missing_field(field, expected, observed, tolerance)
    end
  end

  defp verify_field(field, expected, observed, tolerance) do
    %{
      "field" => field,
      "status" => if(observed == expected, do: "pass", else: "fail"),
      "expected" => expected,
      "observed" => observed,
      "tolerance" => tolerance
    }
  end

  defp missing_field(field, expected, observed, tolerance) do
    %{
      "field" => field,
      "status" => "fail",
      "expected" => expected,
      "observed" => observed,
      "reason" => "missing_or_invalid_observation",
      "tolerance" => tolerance
    }
  end

  defp count_rows_by_value(rows, key) do
    rows
    |> Enum.map(&(Map.get(&1, key) || "unknown"))
    |> Enum.frequencies()
    |> Map.new(fn {value, count} -> {to_string(value), count} end)
  end

  defp numeric_vector?(values) when is_list(values),
    do: Enum.all?(values, &(is_integer(&1) or is_float(&1)))

  defp numeric_vector?(_values), do: false
end
