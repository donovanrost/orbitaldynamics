defmodule Orbital.MissionAnalysis.Screening do
  @moduledoc """
  Optional proof and bounding capabilities of a window-refinement policy.

  A `WindowRefinement` may name a `screening` module that implements this
  behaviour. The engine then asks it, instead of evaluating every sample, for

    * a bound that excludes a whole request window (`exclusion/4`) and whether the
      remaining work fits a sample budget (`within_budget?/5`);
    * candidate time spans for partial-window opportunity search (`candidate_intervals/4`);
    * proved intervals over which a path rule holds (`interval_proofs/4`);
    * an energy-reserve certificate for a resource model (`reserve_certificate/7`);
    * whether discovery shards can be built for local workers (`local_discovery?/1`).

  Every callback is optional and only speeds up or skips evaluation; a proof must
  never change a result the full evaluation would produce. The engine functions
  here dispatch on `refinement.screening` and return the "no capability" answer
  (`nil`, `false`, `[]`) when it is `nil` or lacks the callback.
  """

  @doc "Evidence that `request` can have no opportunity for `asset`, or nil."
  @callback exclusion(
              refinement :: struct(),
              asset :: struct(),
              session :: map(),
              request :: struct()
            ) :: map() | nil

  @doc "Sorted disjoint candidate time spans. All omitted times must be proved infeasible."
  @callback candidate_intervals(struct(), struct(), map(), struct()) ::
              [{number(), number()}] | nil

  @doc "True when the screened work for `assets` and `requests` fits within `limit` samples."
  @callback within_budget?(
              assets :: [struct()],
              requests :: [struct()],
              context :: term(),
              refinement :: struct(),
              limit :: non_neg_integer()
            ) :: boolean()

  @doc """
  Proved-interval tables for one asset's attitude plan: `{table_name, index_field, rows}`
  per kind of proof. Rows are indexed by `Orbital.MissionAnalysis.Path.IntervalIndex`.
  """
  @callback interval_proofs(cache :: map(), asset :: struct(), plan :: map(), mode :: term()) ::
              [{String.t(), String.t(), [map()]}]

  @doc "A reserve certificate, a request for local battery transfers on a route, or nil."
  @callback reserve_certificate(
              model :: map(),
              asset :: struct(),
              segments :: list(),
              grids :: list() | {:route, map()},
              policy :: map(),
              state_at :: function(),
              cache :: map()
            ) :: map() | {:refine, (list() -> map() | nil)} | nil

  @doc "True when the refinement can build per-shard samplers for local discovery workers."
  @callback portable_discovery?(refinement :: struct()) :: boolean()
  @callback local_discovery?(refinement :: struct()) :: boolean()

  @doc """
  Project deterministic final resource replay onto one spacecraft. The projector
  runs on the coordinator. Its returned function builds a self-contained
  refinement on a worker, preserving the original sampler and proof semantics.
  Return nil when independent replay is unavailable.
  """
  @callback resource_projector(struct(), term()) :: (String.t() -> (-> struct())) | nil

  @doc """
  Opt into independent, uncharged idle horizon preparation. The projected
  sampler and path lookups must yield exactly the original certificate given
  only the asset's path rules, modes and sessions. Return nil otherwise.
  """
  @callback horizon_projector(struct(), term()) :: (String.t() -> (-> struct())) | nil

  @doc "See `c:horizon_projector/2`."
  def horizon_projector(refinement, context),
    do: call(refinement, :horizon_projector, [refinement, context], nil)

  @doc "Build a selector returning candidate requests in original order per spacecraft."
  @callback request_selector(struct(), list(), list(), term()) :: (struct() -> list()) | nil
  def request_selector(refinement, assets, requests, context),
    do: call(refinement, :request_selector, [refinement, assets, requests, context], nil)

  @doc """
  Build a fleet-wide request index that can query a worker's projected refinement.

  When the worker sets `:plan_pairs`, the selector may return `{requests, plans}`.
  Plans are keyed by selected request ID and hold `{session, assumptions, intervals}`
  for validated, unsegmented pairs. They are local to this asset and available as
  `:pair_plans` during admission and batch search. Unplanned requests run normally.
  """
  @callback projected_selector(struct(), list(), list(), term()) :: function() | nil
  def projected_selector(refinement, assets, requests, scene),
    do: call(refinement, :projected_selector, [refinement, assets, requests, scene], nil)

  @doc false
  def valid_grid_budget?({:per_spacecraft, n}),
    do: is_integer(n) and n in 1..Orbital.MissionAnalysis.Admission.legacy_max()

  def valid_grid_budget?(n),
    do: is_integer(n) and n in 1..Orbital.MissionAnalysis.Admission.legacy_max()

  @doc "Upper bound on retained grid samples for a selected pair, given its full-grid admission cost."
  @callback indexed_samples(struct(), struct(), struct(), term(), number(), pos_integer()) ::
              non_neg_integer()
  def indexed_samples(refinement, asset, request, context, scan_step, full),
    do:
      call(
        refinement,
        :indexed_samples,
        [refinement, asset, request, context, scan_step, full],
        full
      )

  @callback certified_interiors(struct(), struct(), term(), struct()) :: [{number(), number()}]
  def certified_interiors(refinement, asset, session, request),
    do: call(refinement, :certified_interiors, [refinement, asset, session, request], [])

  @doc "Prepare fixed-pose path and solar bounds for one immutable planning job."
  @callback standby(struct(), struct(), map(), function(), map()) :: map() | nil
  def standby(refinement, asset, policy, state_at, cache),
    do: call(refinement, :standby, [refinement, asset, policy, state_at, cache], nil)

  @doc "Packed spacecraft position balls for the refinement's exact sampler and scene."
  @callback position_cells(struct(), struct(), struct()) :: binary() | nil
  def position_cells(refinement, asset, scene),
    do: call(refinement, :position_cells, [refinement, asset, scene], nil)

  @doc "Return summary decoders keyed by request ID. Missing keys and fallback tuples use the scalar runner."
  @callback search_batch(struct(), struct(), list(), term(), struct()) :: map()
  def search_batch(refinement, asset, requests, scene, policy),
    do: call(refinement, :search_batch, [refinement, asset, requests, scene, policy], %{})

  @doc "Certify the stationary suffix of an unbooked terminal plan, or retain sampled replay."
  @callback idle_horizon(struct(), struct(), map(), map(), function(), map()) :: map() | nil
  def idle_horizon(refinement, asset, plan, terminal, state_at, cache),
    do: call(refinement, :idle_horizon, [refinement, asset, plan, terminal, state_at, cache], nil)

  @doc "Return a covered trajectory for native sampling and replay."
  @callback trajectory(struct(), struct(), struct(), number(), number()) ::
              Orbital.Astro.Trajectory.t() | nil
  def trajectory(refinement, asset, scene, a, b),
    do: call(refinement, :trajectory, [refinement, asset, scene, a, b], nil)

  @doc "Prepare illuminated runs and a Sun chord for a stationary battery tail."
  @callback terminal_energy(struct(), struct(), map(), map()) :: map() | nil
  def terminal_energy(refinement, asset, policy, cache),
    do: call(refinement, :terminal_energy, [refinement, asset, policy, cache], nil)

  @optional_callbacks terminal_energy: 4,
                      trajectory: 5,
                      search_batch: 5,
                      idle_horizon: 6,
                      position_cells: 3,
                      standby: 5,
                      certified_interiors: 4,
                      projected_selector: 4,
                      indexed_samples: 6,
                      request_selector: 4,
                      exclusion: 4,
                      candidate_intervals: 4,
                      within_budget?: 5,
                      interval_proofs: 4,
                      reserve_certificate: 7,
                      portable_discovery?: 1,
                      resource_projector: 2,
                      horizon_projector: 2,
                      local_discovery?: 1

  @doc "See `c:exclusion/4`."
  def exclusion(refinement, asset, session, request),
    do: call(refinement, :exclusion, [refinement, asset, session, request], nil)

  @doc "See `c:candidate_intervals/4`."
  def candidate_intervals(refinement, asset, session, request),
    do: call(refinement, :candidate_intervals, [refinement, asset, session, request], nil)

  @doc "See `c:within_budget?/5`."
  def within_budget?(assets, requests, context, refinement, limit),
    do: call(refinement, :within_budget?, [assets, requests, context, refinement, limit], false)

  @doc "Whether the reference adapter can build a self-contained remote worker input."
  def portable_discovery?(refinement),
    do: call(refinement, :portable_discovery?, [refinement], false)

  @doc "See `c:resource_projector/2`."
  def resource_projector(refinement, context),
    do: call(refinement, :resource_projector, [refinement, context], nil)

  @doc "See `c:local_discovery?/1`."
  def local_discovery?(refinement),
    do: call(refinement, :local_discovery?, [refinement], false)

  @doc "See `c:interval_proofs/4`; the refinement is the cache's `:limb_refinement`."
  def interval_proofs(cache, asset, plan, mode),
    do: call(Map.get(cache, :limb_refinement), :interval_proofs, [cache, asset, plan, mode], [])

  @doc "See `c:reserve_certificate/7`; the refinement is the cache's `:idle_battery_source`."
  def reserve_certificate(%{session: %{storage: :equivalent_circuit}}, _, _, _, _, _, _) do
    Orbital.MissionAnalysis.Budget.count_stage("circuit_certificate_declined")
    nil
  end

  def reserve_certificate(%{initial: %{"arrays" => _}}, _, _, _, _, _, _) do
    Orbital.MissionAnalysis.Budget.count_stage("array_certificate_declined")
    nil
  end

  def reserve_certificate(model, asset, segments, grids, policy, state_at, cache) do
    case cache do
      %{idle_battery_source: {^state_at, refinement}} ->
        call(
          refinement,
          :reserve_certificate,
          [model, asset, segments, grids, policy, state_at, cache],
          nil
        )

      _ ->
        nil
    end
  end

  defp call(%{screening: module}, callback, args, default)
       when is_atom(module) and module != nil do
    if Code.ensure_loaded?(module) and function_exported?(module, callback, length(args)),
      do: apply(module, callback, args),
      else: default
  end

  defp call(_refinement, _callback, _args, default), do: default
end
