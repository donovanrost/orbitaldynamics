defmodule Orbital.Timeline.Transitions.RevisionReplay do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias Orbital.Activity.Timeline.RevisionIdentity

  @schema_contract RevisionIdentity.schema_contract()
  @identity_scheme RevisionIdentity.identity_scheme()
  @canonicalization RevisionIdentity.canonicalization()
  @revision_id_prefix "timeline_revision.sha256:"
  @batch_id_prefix "timeline_transition_batch.sha256:"

  defdelegate schema_contract, to: RevisionIdentity
  defdelegate identity_scheme, to: RevisionIdentity
  defdelegate canonicalization, to: RevisionIdentity

  def put_revision_evidence(
        report,
        source_activities,
        opts
      )
      when is_map(report) and is_list(source_activities) and is_list(opts) do
    if Keyword.get(opts, :timeline_revision?, false) do
      evidence =
        revision_evidence(
          source_activities,
          Map.get(report, "applications", []),
          Map.get(report, "selected_activities", []),
          opts
        )

      report
      |> Map.update("applications", [], fn applications ->
        Enum.map(applications, &Map.put(&1, "timeline_revision", evidence))
      end)
      |> Map.put("timeline_revision", evidence)
    else
      report
    end
  end

  def replay(
        source_activities,
        replacement_activities,
        replay_report,
        opts
      )
      when is_list(source_activities) and is_list(replacement_activities) and is_list(opts) do
    with {:ok, expected} <- replay_evidence(replay_report),
         actual_prior_revision_id <-
           revision_id(
             source_activities,
             opts
           ),
         :ok <- prior_revision_matches(expected, actual_prior_revision_id),
         actual_report <-
           Orbital.Timeline.Transitions.TransitionApplication.transition_application_report(
             source_activities,
             replacement_activities,
             Keyword.put(opts, :timeline_revision?, true)
           ),
         {:ok, actual} <- replay_evidence(actual_report),
         :ok <- transition_batch_matches(expected, actual),
         :ok <- replacement_revision_matches(expected, actual) do
      {:ok, actual_report}
    end
  end

  def replay(
        _source_activities,
        _replacement_activities,
        _replay_report,
        _opts
      ) do
    {:error,
     %{
       "error_type" => "invalid_replay_input",
       "reason" =>
         "source and replacement activities must be lists and options must be a keyword list"
     }}
  end

  def revision_evidence(
        source_activities,
        applications,
        selected_activities,
        opts
      ) do
    %{
      "schema_contract" => @schema_contract,
      "identity_scheme" => @identity_scheme,
      "canonicalization" => @canonicalization,
      "prior_revision_id" => revision_id(source_activities, opts),
      "transition_batch_id" => content_id(@batch_id_prefix, applications),
      "replacement_revision_id" => content_id(@revision_id_prefix, selected_activities)
    }
  end

  def replay_evidence(
        %{
          "schema_contract" => "timeline_transition_application_report.v2",
          "timeline_revision" => %{} = evidence
        } = report
      ) do
    with {:ok, evidence} <- validate_evidence(evidence),
         :ok <- validate_replay_row_copies(report, evidence) do
      {:ok, evidence}
    end
  end

  def replay_evidence(%{schema_contract: "timeline_transition_application_report.v2"} = report) do
    report
    |> Encoding.stringify_keys()
    |> replay_evidence()
  end

  def replay_evidence(
        %{"schema_contract" => "timeline_transition_application_report.v2"} = report
      ) do
    if Map.has_key?(report, "timeline_revision") do
      invalid_evidence("malformed_timeline_revision", "$.timeline_revision")
    else
      invalid_evidence("missing_timeline_revision", "$.timeline_revision")
    end
  end

  def replay_evidence(%{}),
    do: invalid_evidence("invalid_transition_application_report", "$.schema_contract")

  def replay_evidence(_value),
    do: invalid_evidence("transition_application_report_must_be_an_object", "$")

  def revision_id(activities, opts \\ []) do
    activities
    |> Orbital.Activity.Timeline.Normalize.normalize_activities(opts)
    |> normalized_revision_id()
  end

  def normalized_revision_id(rows), do: content_id(@revision_id_prefix, rows)

  # Only identity ties need their encoded bytes for ordering. Stream the
  # other rows into the digest instead of retaining an encoded copy of the plan.
  defp content_id(prefix, rows) do
    sorted = :lists.keysort(1, Enum.map(rows, &entry/1))
    hash = :crypto.hash_update(:crypto.hash_init(:sha256), "[")
    digest = hash_rows(sorted, hash, []) |> :crypto.hash_update("]") |> :crypto.hash_final()
    prefix <> Base.encode16(digest, case: :lower)
  end

  defp entry(row) do
    row =
      if is_struct(row) or not Enum.all?(Map.keys(row), &is_binary/1) or
           not Enum.all?(~w(timeline_id activity_id id), fn key ->
             is_binary(Map.get(row, key, ""))
           end), do: Encoding.stringify_keys(row), else: row

    {{Map.get(row, "timeline_id", ""), Map.get(row, "activity_id", ""), Map.get(row, "id", "")},
     row}
  end

  defp hash_rows([], hash, _), do: hash

  defp hash_rows([{key, _}, {other, _} | _] = rows, hash, separator) when key == other do
    {ties, tail} = Enum.split_while(rows, fn {id, _} -> id == key end)

    bytes =
      ties
      |> Enum.map(fn {_, row} -> IO.iodata_to_binary(canonical(row, &canonical/2)) end)
      |> Enum.sort()
      |> Enum.intersperse(?,)

    hash_rows(tail, :crypto.hash_update(hash, [separator, bytes]), ?,)
  end

  defp hash_rows([{_, row} | tail], hash, separator) do
    hash_rows(tail, :crypto.hash_update(hash, [separator, canonical(row, &canonical/2)]), ?,)
  end

  # Sort binary keys directly. Embedded caller terms still need the artifact
  # scalar and key coercions before encoding.
  defp canonical(%{} = map, encode) do
    pairs = :maps.to_list(map)

    if Enum.all?(pairs, fn {key, _} -> is_binary(key) end) do
      :json.encode_key_value_list(:lists.keysort(1, pairs), encode)
    else
      Encoding.canonical_json(Encoding.stringify_keys(map))
    end
  end

  defp canonical(nil, _), do: "null"
  defp canonical(:null, _), do: "null"
  defp canonical(value, _) when is_atom(value), do: Encoding.canonical_json(value)
  defp canonical(value, encode), do: :json.encode_value(value, encode)

  defp validate_evidence(evidence) do
    required = %{
      "schema_contract" => @schema_contract,
      "identity_scheme" => @identity_scheme,
      "canonicalization" => @canonicalization
    }

    cond do
      Enum.any?(required, fn {field, expected} -> Map.get(evidence, field) != expected end) ->
        invalid_evidence("malformed_timeline_revision", "$.timeline_revision")

      not valid_id?(evidence["prior_revision_id"], @revision_id_prefix) ->
        invalid_evidence("malformed_prior_revision_id", "$.timeline_revision.prior_revision_id")

      not valid_id?(evidence["transition_batch_id"], @batch_id_prefix) ->
        invalid_evidence(
          "malformed_transition_batch_id",
          "$.timeline_revision.transition_batch_id"
        )

      not valid_id?(evidence["replacement_revision_id"], @revision_id_prefix) ->
        invalid_evidence(
          "malformed_replacement_revision_id",
          "$.timeline_revision.replacement_revision_id"
        )

      true ->
        {:ok, evidence}
    end
  end

  defp valid_id?(value, prefix) when is_binary(value) do
    String.starts_with?(value, prefix) and byte_size(value) == byte_size(prefix) + 64 and
      value
      |> binary_part(byte_size(prefix), 64)
      |> Orbital.Artifact.Patterns.sha256?()
  end

  defp valid_id?(_value, _prefix), do: false

  defp prior_revision_matches(expected, actual_prior_revision_id) do
    if expected["prior_revision_id"] == actual_prior_revision_id do
      :ok
    else
      {:error,
       %{
         "error_type" => "revision_conflict",
         "conflict_scope" => "prior_revision",
         "expected_prior_revision_id" => expected["prior_revision_id"],
         "actual_prior_revision_id" => actual_prior_revision_id
       }}
    end
  end

  defp validate_replay_row_copies(report, evidence) do
    report
    |> Map.get("applications", [])
    |> Enum.with_index()
    |> Enum.find_value(:ok, fn
      {%{"timeline_revision" => ^evidence}, _index} ->
        false

      {%{}, index} ->
        {:error,
         %{
           "error_type" => "invalid_replay_evidence",
           "reason" => "application_revision_evidence_mismatch",
           "path" => "$.applications[#{index}].timeline_revision"
         }}

      {_row, _index} ->
        false
    end)
  end

  defp transition_batch_matches(expected, actual) do
    if expected["transition_batch_id"] == actual["transition_batch_id"] do
      :ok
    else
      {:error,
       %{
         "error_type" => "batch_conflict",
         "conflict_scope" => "transition_batch",
         "expected_transition_batch_id" => expected["transition_batch_id"],
         "actual_transition_batch_id" => actual["transition_batch_id"]
       }}
    end
  end

  defp replacement_revision_matches(expected, actual) do
    if expected["replacement_revision_id"] == actual["replacement_revision_id"] do
      :ok
    else
      {:error,
       %{
         "error_type" => "revision_conflict",
         "conflict_scope" => "replacement_revision",
         "expected_replacement_revision_id" => expected["replacement_revision_id"],
         "actual_replacement_revision_id" => actual["replacement_revision_id"]
       }}
    end
  end

  defp invalid_evidence(reason, path) do
    {:error,
     %{
       "error_type" => "invalid_replay_evidence",
       "reason" => reason,
       "path" => path
     }}
  end
end
