defmodule Orbital.MissionAnalysis.Resource.Model do
  @moduledoc """
  Mission-owned state evolution over a complete, ordered planning timeline.

  Sessions are opaque and prepared once. State is bounded native map or struct data. JSON projection happens at report output. Each step
  receives midpoint spacecraft state/pointing, explicit mode, scope and phase,
  plus duration in seconds. Its inputs are frozen over that interval. Return
  three-valued checks using Path.Result; unknown stops propagation. All declared
  static discontinuities must be supplied by boundaries/1. Optional
  search_boundaries/2 discovers geometry-dependent boundaries on the checked
  runtime state source and retains its evidence under a separate explicit
  search budget; errors abort analysis and incomplete geometry stays unknown. No interpolation of resource
  state or implicit interpretation of units occurs in the runner.
  """
  @doc "Activity and motion phase names admitted by reference resource configurations."
  def phases,
    do:
      ~w(activity brake hold continuation slew_accelerate slew_cruise slew_decelerate settle ramp_to_tracking)

  @doc "Stable artifact identifier of this resource model (lower_snake, dotted); never a module name."
  @callback id() :: String.t()
  @callback prepare(Orbital.MissionAnalysis.Asset.t(), term(), map()) ::
              {:ok, term(), map()} | {:error, term()}
  @callback initial(term()) :: map()
  @callback boundaries(term()) :: [number()]
  @callback search_boundaries(term(), Orbital.Events.EventSearch.Source.t()) ::
              {:ok, [number()], term()} | {:unknown, term()} | {:error, term()}
  @doc "Whether initial state and step results depend only on their inputs within this prepared session."
  @callback replay_deterministic?(term()) :: boolean()
  @doc """
  Order for compact fleet proposals, requested only at preparation with
  the model session and the asset's mode registry (empty if unavailable).
  `:first_booking` assesses the complete timeline before sampled paths on an
  empty asset. `:append` also does so after its last booking. Any model can
  request early assessment for the asset. Only a violation bypasses paths.
  Insertions and models without a preference default to paths first.
  """
  @callback screen_order(term(), map()) :: :first_booking | :append | :after_paths

  @doc """
  Optionally prepare a prefix of pure step functions for one segment and its
  ordered boundary times, within the remaining evaluation budget. Return []
  to decline. Each function receives the actual state, input and duration
  at consumption and returns the step result.
  Do not call providers, charge work or publish state. Any suffix may be
  discarded if an earlier input, budget or step fails.
  """
  @callback precompute(term(), map(), map(), [number()], non_neg_integer()) ::
              [
                (map(), map(), number() ->
                   {:ok, map(), Orbital.MissionAnalysis.Path.Result.t()} | {:error, term()})
              ]
  @optional_callbacks precompute: 5,
                      search_boundaries: 2,
                      replay_deterministic?: 1,
                      screen_order: 2

  def screen_order(module, session, modes) do
    if function_exported?(module, :screen_order, 2),
      do: module.screen_order(session, modes),
      else: :after_paths
  end

  def reusable?(%{module: module, session: session}),
    do:
      function_exported?(module, :replay_deterministic?, 1) and
        module.replay_deterministic?(session) == true

  @callback step(map(), map(), number(), term()) ::
              {:ok, map(), Orbital.MissionAnalysis.Path.Result.t()} | {:error, term()}
end
