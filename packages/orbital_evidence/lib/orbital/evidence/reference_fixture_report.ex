defmodule Orbital.Evidence.ReferenceFixtureReport do
  @moduledoc """
  Builds the `validation_reference_fixture_report.v1` rollup: every curated reference fixture
  verified against its observations.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Evidence.{ReferenceFixtures, ReferenceFixtureVerification}

  @doc """
  Verifies every reference fixture against `observations_by_fixture` (fixture id => observations;
  a missing entry is verified as an empty observation map).
  """
  def build(observations_by_fixture) when is_map(observations_by_fixture) do
    reference_fixtures = ReferenceFixtures.all()
    observations_by_fixture = Encoding.stringify_keys(observations_by_fixture, keys_only: true)

    reports =
      reference_fixtures
      |> Map.keys()
      |> Enum.sort()
      |> Enum.map(fn id ->
        case ReferenceFixtureVerification.verify(id, Map.get(observations_by_fixture, id, %{})) do
          {:ok, report} ->
            report

          {:error, reason} ->
            reference_fixture_error_report(id, reason, reference_fixtures)
        end
      end)

    %{
      "schema_contract" => "validation_reference_fixture_report.v1",
      "status" => if(Enum.all?(reports, &(&1["status"] == "pass")), do: "pass", else: "fail"),
      "fixture_count" => length(reports),
      "status_counts" => count_rows_by_value(reports, "status"),
      "reports" => reports
    }
  end

  defp reference_fixture_error_report(id, reason, reference_fixtures) do
    {:ok, fixture} = Map.fetch(reference_fixtures, id)

    %{
      "schema_contract" => "validation_reference_report.v1",
      "fixture_id" => id,
      "model_id" => fixture["model_id"],
      "validation_level" => fixture["validation_level"],
      "status" => "fail",
      "status_counts" => %{"fail" => 1},
      "checks" => [
        %{
          "field" => "observations",
          "status" => "fail",
          "expected" => "valid observations map",
          "observed" => inspect(reason),
          "tolerance" => "valid observations map"
        }
      ]
    }
  end

  defp count_rows_by_value(rows, key) do
    rows
    |> Enum.map(&(Map.get(&1, key) || "unknown"))
    |> Enum.frequencies()
    |> Map.new(fn {value, count} -> {to_string(value), count} end)
  end
end
