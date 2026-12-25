defmodule Orbital.Evidence.ModelReport.FixtureSummary do
  @moduledoc "Bounded projection of the native external reference checks. Indexed samples share a field group."
  alias Orbital.Artifact.{Catalog, Encoding}

  def from_native(%{"schema_contract" => "validation_reference_report.v1"} = report) do
    with {:ok, _} <- Catalog.validate(report),
         :ok <- validate_events(report) do
      groups =
        report["checks"]
        |> Enum.group_by(fn check -> Regex.replace(~r/\.\d+\./, check["field"], ".*.") end)
        |> Map.new(fn {field, checks} -> {field, group(checks)} end)

      summary =
        report
        |> Map.take(~w(fixture_id status status_counts bundle_identity claim_boundary))
        |> Map.merge(%{
          "native_contract" => report["schema_contract"],
          "native_sha256" => Encoding.content_digest(report),
          "check_count" => length(report["checks"]),
          "groups" => groups
        })

      if valid?(summary), do: {:ok, summary}, else: {:error, :invalid_fixture_summary}
    end
  end

  defp validate_events(%{"event_comparisons" => artifacts}) when is_map(artifacts) do
    Enum.reduce_while(artifacts, :ok, fn {_, artifact}, :ok ->
      case Catalog.validate(artifact) do
        {:ok, _} -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp validate_events(%{"event_comparisons" => _}), do: {:error, :invalid_event_comparisons}
  defp validate_events(_), do: :ok

  defp group(checks) do
    case Enum.uniq_by(checks, & &1["tolerance"]) do
      [%{"tolerance" => tolerance}] -> group(checks, tolerance)
      _ -> :mixed_tolerances
    end
  end

  defp group(checks, tolerance) do
    errors = for c <- checks, e = c["error"] || c["max_abs_error"], is_number(e), do: e

    %{
      "count" => length(checks),
      "failed" => Enum.count(checks, &(&1["status"] == "fail")),
      "max_error" => Enum.max(errors, fn -> nil end),
      "tolerance" => tolerance
    }
  end

  def valid?(%{
        "native_contract" => "validation_reference_report.v1",
        "native_sha256" => sha,
        "fixture_id" => id,
        "check_count" => n,
        "groups" => groups,
        "status_counts" => counts,
        "bundle_identity" => identity,
        "claim_boundary" => limits,
        "status" => status
      })
      when is_binary(id) and is_integer(n) and n > 0 and is_map(groups) and is_map(identity) and
             is_list(limits) do
    rows = Map.values(groups)

    if Enum.all?(rows, &valid_group?/1) do
      failed = Enum.sum(Enum.map(rows, & &1["failed"]))

      expected =
        %{"pass" => n - failed, "fail" => failed} |> Map.reject(fn {_, count} -> count == 0 end)

      Enum.sum(Enum.map(rows, & &1["count"])) == n and expected == counts and
        status == if(failed == 0, do: "pass", else: "fail") and digest?(sha) and
        Enum.all?(
          ~w(manifest_sha256 source_identity_sha256 result_sha256),
          &digest?(identity[&1])
        )
    else
      false
    end
  end

  def valid?(_), do: false

  defp valid_group?(%{
         "count" => n,
         "failed" => failed,
         "max_error" => peak,
         "tolerance" => bound
       })
       when is_integer(n) and n > 0 and is_integer(failed) and failed >= 0 and failed <= n do
    case bound do
      "exact" ->
        is_nil(peak)

      b when is_number(b) and b >= 0 ->
        (is_nil(peak) and failed == n) or
          (is_number(peak) and peak >= 0 and (peak <= b or failed > 0))

      _ ->
        false
    end
  end

  defp valid_group?(_), do: false
  defp digest?(s), do: is_binary(s) and Regex.match?(~r/^[0-9a-f]{64}$/, s)
end
