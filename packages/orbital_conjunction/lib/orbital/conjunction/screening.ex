defmodule Orbital.Conjunction.Screening do
  @moduledoc """
  Triage a pinned collection of received CDMs. The caller supplies the analysis
  epoch and risk policy. Each accepted message appears in one event history.
  """
  alias Orbital.Artifact.{Encoding, Dataset}
  alias Orbital.Astro.EarthOrientation.{Parameters, Timeline, Series, Coefficients, CIPTable}
  alias Orbital.Ccsds.Cdm
  alias Orbital.Conjunction.Screening.{Assessment, Assumptions, Events, Policy, ReportSpec}
  alias Orbital.Foundation.{Epoch, LeapSeconds}

  def run(members, policy, opts), do: evaluate(members, policy, opts, nil)

  def replay(members, policy, opts, %{"ref" => _, "selection" => selection} = lock)
      when is_map(selection),
      do: evaluate(members, policy, opts, lock)

  def replay(_, _, _, _), do: {:error, :invalid_screening_lock}

  defp evaluate(members, %Policy{fields: fields} = policy, opts, expected) when is_list(opts) do
    with {:ok, ^policy} <- Policy.parse(fields),
         {:ok, opts} <- options(opts),
         {:ok, assumed, digest} <-
           Assumptions.prepare(Keyword.get(opts, :assumed_covariance, %{})),
         {:ok, epoch} <- Epoch.convert(opts[:analysis_epoch], :tai),
         {:ok, eop, binding} <- orientation(opts[:earth_orientation]),
         {:ok, files, dataset} <- collection(members, opts) do
      selection = %{
        "contract" => "conjunction_screening_report.v4",
        "assumed_covariance_sha256" => digest,
        "analysis_tai_s" => epoch.seconds_since_j2000,
        "earth_orientation" => binding,
        "leap_seconds" => Dataset.ref(LeapSeconds.dataset()),
        "coefficients" => Dataset.ref(Coefficients.dataset()),
        "policy_sha256" => policy.digest,
        "cdm_profile" => Atom.to_string(opts[:cdm_profile]),
        "on_member_error" => Atom.to_string(opts[:on_member_error])
      }

      with :ok <- verify_inputs(expected, Dataset.ref(dataset), selection),
           {:ok, result} <- build(files, dataset, fields, eop, selection, assumed) do
        if is_nil(expected) or expected == result.lock,
          do: {:ok, result},
          else: {:error, :screening_lock_mismatch}
      end
    else
      {:ok, %Policy{}} -> {:error, :invalid_policy_digest}
      {:error, _} = error -> error
    end
  end

  defp evaluate(_, _, _, _), do: {:error, :invalid_screening_inputs}

  defp verify_inputs(nil, _, _), do: :ok

  defp verify_inputs(lock, ref, s) do
    expected = lock["selection"]

    cond do
      ref != lock["ref"] ->
        {:error, :member_bytes_mismatch}

      s["policy_sha256"] != expected["policy_sha256"] ->
        {:error, :policy_mismatch}

      s["earth_orientation"] != expected["earth_orientation"] ->
        {:error, :earth_orientation_mismatch}

      s != Map.delete(expected, "report_sha256") ->
        {:error, :screening_lock_mismatch}

      true ->
        :ok
    end
  end

  defp build(files, dataset, fields, eop, selection, assumed) do
    analysis = selection["analysis_tai_s"]
    profile = if selection["cdm_profile"] == "producer", do: :producer, else: :strict
    {rows, updates} = members(files, dataset, analysis, fields, eop, assumed, profile)

    cond do
      not Assumptions.targets?(assumed, updates) ->
        {:error, :invalid_assumed_covariance_target}

      selection["on_member_error"] == "fail" and
          Enum.any?(rows, &(&1["status"] in ~w(rejected conflict))) ->
        {:error, {:member_errors, rows}}

      true ->
        events = Events.group(updates, fields["tca_tolerance_s"], analysis)

        report = %{
          "schema_contract" => selection["contract"],
          "selection" => selection,
          "assessment_scope" => ReportSpec.assessment_scope(),
          "policy" => fields,
          "dataset" => Dataset.to_map(dataset),
          "members" => rows,
          "events" => events,
          "counts" => ReportSpec.counts(rows, events)
        }

        digest = ReportSpec.digest(report)
        report = Map.put(report, "report_sha256", digest)

        lock = %{
          "role" => "conjunction_data_messages",
          "ref" => Dataset.ref(dataset),
          "selection" => Map.put(selection, "report_sha256", digest)
        }

        {:ok, %{report: report, lock: lock}}
    end
  end

  defp options(opts) do
    with true <- Keyword.keyword?(opts) and Enum.uniq(Keyword.keys(opts)) == Keyword.keys(opts),
         {:ok, o} <-
           Keyword.validate(opts, [
             :analysis_epoch,
             :assumed_covariance,
             :source,
             :retrieved_at,
             :version,
             :earth_orientation,
             cdm_profile: :strict,
             on_member_error: :exclude
           ]),
         true <- is_nil(o[:retrieved_at]) or is_struct(o[:retrieved_at], DateTime),
         true <- o[:cdm_profile] in [:strict, :producer],
         true <- o[:on_member_error] in [:fail, :exclude] do
      {:ok, o}
    else
      _ -> {:error, :invalid_screening_options}
    end
  end

  defp orientation(nil), do: {:ok, nil, %{"mode" => "none"}}

  defp orientation(%Parameters{supplied: fields}) do
    with {:ok, p} <- Parameters.new(fields),
         do: {:ok, p, %{"mode" => "constant", "parameters" => Encoding.encode_value(fields)}}
  end

  defp orientation(%Timeline{source: %Series{dataset: %Dataset{} = d}, cip: cip} = t) do
    if cip == :exact or is_struct(cip, CIPTable) do
      grid =
        if cip == :exact,
          do: "exact",
          else: Encoding.encode_value(Map.take(cip, [:first_tt_s, :last_tt_s, :step_s]))

      {:ok, t,
       %{
         "mode" => "timeline",
         "dataset_ref" => Dataset.ref(d),
         "cip" => grid,
         "source" => Encoding.encode_value(Timeline.describe(t))
       }}
    else
      {:error, :invalid_earth_orientation}
    end
  end

  defp orientation(_), do: {:error, :invalid_earth_orientation}

  defp collection(members, opts) when is_list(members) do
    if Enum.all?(members, fn
         {n, b} -> is_binary(n) and String.valid?(n) and is_binary(b)
         _ -> false
       end) do
      files =
        members
        |> Enum.map(fn {n, b} -> {String.normalize(n, :nfc), b} end)
        |> Enum.sort_by(&elem(&1, 0))

      provenance =
        if dt = opts[:retrieved_at], do: %{"retrieved_at" => DateTime.to_iso8601(dt)}, else: %{}

      fields = %{
        "kind" => "conjunction_data_messages",
        "source" => opts[:source],
        "provenance" => provenance
      }

      fields =
        if Keyword.has_key?(opts, :version),
          do: Map.put(fields, "version", opts[:version]),
          else: fields

      {:ok, files, Dataset.collection!(fields, files)}
    else
      {:error, :invalid_member}
    end
  rescue
    ArgumentError -> {:error, :invalid_collection}
  end

  defp collection(_, _), do: {:error, :invalid_collection}

  defp members(files, dataset, analysis, policy, eop, assumed, profile) do
    {rejected, groups} =
      Enum.zip_reduce(files, dataset.members, {[], %{}}, fn {name, bytes},
                                                            meta,
                                                            {errors, groups} ->
        case decode(bytes, profile) do
          {:ok, msg, tca, created} ->
            key = {msg.header.originator, msg.header.message_id}
            entry = {name, meta["sha256"], msg, tca, created}
            {errors, Map.update(groups, key, [entry], &[entry | &1])}

          {:error, error} ->
            {[%{"name" => name, "status" => "rejected", "error" => error} | errors], groups}
        end
      end)

    {rows, updates} =
      Enum.reduce(groups, {rejected, []}, fn {{origin, id}, entries}, {rows, updates} ->
        [{representative, sha, msg, tca, created} | _] = entries = Enum.reverse(entries)
        conflict = Enum.any?(entries, &(elem(&1, 1) != sha))

        rows =
          Enum.reduce(entries, rows, fn {name, _, decoded, _, _}, acc ->
            base = %{
              "deviations" => Encoding.encode_value(decoded.deviations),
              "name" => name,
              "message_id" => id,
              "originator" => origin
            }

            status =
              cond do
                conflict -> %{"status" => "conflict"}
                name == representative -> %{"status" => "accepted"}
                true -> %{"status" => "duplicate", "duplicate_of" => representative}
              end

            [Map.merge(base, status) | acc]
          end)

        if conflict,
          do: {rows, updates},
          else:
            {rows,
             [
               Assessment.build(
                 representative,
                 msg,
                 created,
                 tca,
                 analysis,
                 policy,
                 eop,
                 Map.get(assumed, representative, %{})
               )
               | updates
             ]}
      end)

    {Enum.sort_by(rows, & &1["name"]), updates}
  end

  defp decode(bytes, profile) do
    with {:ok, msg} <- Cdm.decode(bytes, profile: profile),
         {:ok, tca} <- Assessment.tai(msg.relative["TCA"]),
         {:ok, created} <- Assessment.tai(msg.header.creation_date) do
      {:ok, msg, tca, created}
    else
      {:error, %Orbital.Ccsds.ParseError{} = e} ->
        details = Encoding.encode_value(Map.take(e, [:line, :reason, :keyword]))

        if is_binary(e.keyword) and not String.valid?(e.keyword) do
          {:error,
           details |> Map.delete("keyword") |> Map.put("keyword_hex", Base.encode16(e.keyword))}
        else
          {:error, details}
        end

      {:error, reason} ->
        {:error, %{"reason" => to_string(reason)}}
    end
  end
end
