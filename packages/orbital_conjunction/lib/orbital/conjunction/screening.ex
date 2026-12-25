defmodule Orbital.Conjunction.Screening do
  @moduledoc """
  Triage a pinned collection of received CDMs. The caller supplies the analysis
  epoch and risk policy. Each accepted message appears in one event history.
  """
  alias Orbital.Artifact.{Encoding, Dataset}
  alias Orbital.Astro.EarthOrientation.{Parameters, Timeline, Series, Coefficients, CIPTable}
  alias Orbital.Conjunction.Screening.{Assumptions, Engine, Policy, Transport}
  alias Orbital.Foundation.{Epoch, LeapSeconds}

  @doc "Write a framed report atomically to a new directory. Returns metadata and a replay lock."
  def run_to(input, policy, opts, path) when is_binary(path),
    do: evaluate(input, policy, opts, nil, path)

  def run_to(_, _, _, _), do: {:error, :invalid_destination}

  @doc "Recompute and publish only if the replay lock matches."
  def replay_to(input, policy, opts, %{"ref" => _, "selection" => s} = lock, path)
      when is_map(s) and is_binary(path),
      do: evaluate(input, policy, opts, lock, path)

  def replay_to(_, _, _, _, _), do: {:error, :invalid_screening_lock}

  @doc "Check the framing, content digest, ledger, assessments and reconstructed event histories."
  def verify(path, opts \\ []), do: Orbital.Conjunction.Screening.Verify.run(path, opts)

  @doc "Read canonical ledger, events or updates rows lazily. Verify the directory before use."
  defdelegate rows(path, name), to: Transport

  @doc "Reassemble a small framed report as a v4 map."
  defdelegate materialize(path), to: Transport

  @doc """
  Materialize a small report from an enumerable of named binaries or
  `{:ndm, xml_chunks}`. Use `run_to/4` for collections larger than memory.
  """
  def run(members, policy, opts), do: evaluate(members, policy, opts, nil, nil)

  def replay(members, policy, opts, %{"ref" => _, "selection" => selection} = lock)
      when is_map(selection),
      do: evaluate(members, policy, opts, lock, nil)

  def replay(_, _, _, _), do: {:error, :invalid_screening_lock}

  defp evaluate(members, %Policy{fields: fields} = policy, opts, expected, path)
       when is_list(opts) do
    with {:ok, ^policy} <- Policy.parse(fields),
         {:ok, opts} <- options(opts),
         {:ok, assumed, digest} <-
           Assumptions.prepare(Keyword.get(opts, :assumed_covariance, %{})),
         {:ok, epoch} <- Epoch.convert(opts[:analysis_epoch], :tai),
         {:ok, eop, binding} <- orientation(opts[:earth_orientation]) do
      selection = %{
        "contract" => "conjunction_screening_report.v4",
        "assumed_covariance_sha256" => digest,
        "analysis_tai_s" => Epoch.to_seconds(epoch),
        "earth_orientation" => binding,
        "leap_seconds" => Dataset.ref(LeapSeconds.dataset()),
        "coefficients" => Dataset.ref(Coefficients.dataset()),
        "policy_sha256" => policy.digest,
        "cdm_profile" => Atom.to_string(opts[:cdm_profile]),
        "on_member_error" => Atom.to_string(opts[:on_member_error])
      }

      case verify_selection(expected, selection) do
        :ok -> :ok
        {:error, reason} -> Engine.fail(reason)
      end

      env = %{
        expected: expected,
        policy: fields,
        selection: selection,
        assumed: assumed,
        eop: eop,
        profile: opts[:cdm_profile],
        workers: opts[:workers],
        dataset: dataset(opts),
        verify: false
      }

      build = fn ctx ->
        {report, ref} = Engine.build(members, env, ctx)

        lock = %{
          "role" => "conjunction_data_messages",
          "ref" => ref,
          "selection" => Map.put(selection, "report_sha256", report["report_sha256"])
        }

        if is_nil(expected) or expected == lock,
          do: {:ok, %{report: report, lock: lock}},
          else: {:error, :screening_lock_mismatch}
      end

      if path, do: Transport.publish(path, opts, build), else: build.(nil)
    else
      {:ok, %Policy{}} -> {:error, :invalid_policy_digest}
      {:error, _} = error -> error
    end
  rescue
    e in File.Error -> {:error, e.reason}
  catch
    {:screening, reason} -> {:error, reason}
  end

  defp evaluate(_, _, _, _, _), do: {:error, :invalid_screening_inputs}

  defp verify_selection(nil, _), do: :ok

  defp verify_selection(lock, s) do
    expected = lock["selection"]

    cond do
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
             :work_dir,
             workers: 1,
             sort_bytes: 524_288,
             cdm_profile: :strict,
             on_member_error: :exclude
           ]),
         true <- is_nil(o[:retrieved_at]) or is_struct(o[:retrieved_at], DateTime),
         true <- is_integer(o[:workers]) and o[:workers] > 0,
         true <- is_integer(o[:sort_bytes]) and o[:sort_bytes] > 0,
         true <- is_nil(o[:work_dir]) or is_binary(o[:work_dir]),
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

  defp dataset(opts) do
    provenance =
      if dt = opts[:retrieved_at], do: %{"retrieved_at" => DateTime.to_iso8601(dt)}, else: %{}

    fields = %{
      "kind" => "conjunction_data_messages",
      "source" => opts[:source],
      "provenance" => provenance
    }

    if Keyword.has_key?(opts, :version),
      do: Map.put(fields, "version", opts[:version]),
      else: fields
  end
end
