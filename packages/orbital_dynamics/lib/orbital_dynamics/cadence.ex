defmodule OrbitalDynamics.Cadence do
  @moduledoc """
  The Cadence adapter over the generic scheduler-handoff manifest.

  `OrbitalDynamics.HandoffManifest` builds scheduler-neutral manifests
  (`provider: "cadence"` is data on the activity's handoff facet). This
  namespace holds what is specific to the scheduler consumer: the explicit
  adapter behaviour (`OrbitalDynamics.Cadence.Adapter`), the no-write
  consumer conformance dry-run (`OrbitalDynamics.Cadence.ConsumerConformance`)
  and its outer-input admission. Nothing here writes to the scheduler.
  """

  alias OrbitalDynamics.Cadence.{ConsumerConformance, OuterAdmission}

  @doc """
  Declares the consumer-conformance dry-run model and its known limits.
  """
  def capability do
    %{
      model: :explicit_adapter_dry_run_only,
      adapter_contract: "cadence_consumer_dry_run_adapter.v1",
      operations: ["dry_run"],
      writes: false,
      supported_sources: ["campaign_strategy.v3", "scheduler_handoff_manifest.v1"],
      result_type: "cadence_consumer_conformance.v1",
      idempotency: :deterministic_semantic_request_identity,
      max_adapter_options: 2_048,
      execution_modes: [
        :synchronous_trusted_adapter,
        :bounded_monitored_callback_lifecycle
      ],
      bounded_callback_lifecycle: %{
        api: :bounded_dry_run_4,
        timeout_option: :timeout,
        deadline: :single_monotonic_deadline,
        callback_phases: [:capabilities, :dry_run],
        controller: :separately_monitors_original_caller_and_direct_worker,
        guardian: :independently_monitors_caller_controller_and_direct_worker,
        caller_cancellation: :kills_and_drains_direct_worker,
        controller_shutdown: :guardian_kills_and_drains_direct_worker,
        trapping_direct_worker: :killed_and_drained,
        timed_out_worker: :killed_and_drained
      },
      outer_admission: OuterAdmission.limits(),
      known_limits: [
        :does_not_supply_a_cadence_consumer,
        :does_not_create_update_write_or_mutate,
        :does_not_replace_operator_authority,
        :synchronous_path_executes_adapter_in_caller_process,
        :bounded_lifecycle_is_not_a_malicious_code_sandbox,
        :bounded_lifecycle_does_not_guarantee_descendant_process_containment,
        :bounded_lifecycle_does_not_contain_adapter_side_effects,
        :does_not_supply_a_live_cadence_client,
        :does_not_establish_downstream_consumer_acceptance
      ]
    }
  end

  @doc """
  Validates a V3 campaign strategy handoff and asks an explicit adapter to
  evaluate it without writing or mutating scheduler state.

  The input may be a complete `campaign_strategy.v3` artifact with an embedded
  scheduler handoff manifest or the bound `scheduler_handoff_manifest.v1`
  itself. A fixed whole-input admission pass runs before schema inference,
  manifest extraction, or delegation. Returns a typed, deterministic
  conformance map or a typed error tuple; adapter failures are contained.
  Adapter callbacks execute synchronously in the caller process, so this
  path requires a trusted adapter.
  """
  @spec dry_run(term(), module(), keyword()) :: {:ok, map()} | {:error, map()}
  def dry_run(artifact_or_manifest, adapter, opts \\ []) do
    ConsumerConformance.run(artifact_or_manifest, adapter, opts)
  end

  @doc """
  Performs the same no-write consumer conformance dry-run while containing each
  adapter callback in a monitored worker process under one monotonic deadline.

  `lifecycle_opts` must contain exactly one positive integer `:timeout` in
  milliseconds. This is process-lifecycle containment for the direct callback
  workers only, not a malicious-code sandbox.
  """
  @spec bounded_dry_run(term(), module(), keyword(), keyword()) ::
          {:ok, map()} | {:error, map()}
  def bounded_dry_run(artifact_or_manifest, adapter, adapter_opts, lifecycle_opts) do
    ConsumerConformance.run(artifact_or_manifest, adapter, adapter_opts, lifecycle_opts)
  end
end
