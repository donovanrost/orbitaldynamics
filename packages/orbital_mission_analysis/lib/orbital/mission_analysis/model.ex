defmodule Orbital.MissionAnalysis.Model do
  @moduledoc """
  Mission-specific physics behind the mission-independent analysis runner.

  `prepare/3` receives a request, an asset's explicitly declared payload
  configuration, and caller-owned context. It validates those inputs once and
  returns an opaque evaluation session plus JSON-safe assumptions. The runner
  has no knowledge of targets, celestial bodies, illumination, or imaging.

  `evaluate/3` evaluates one state and its preceding state (or nil). A successful
  evaluation is evidence about required performance, not achieved spacecraft
  behavior. Provider failures return errors; physical infeasibility returns
  failed checks. Models must not change the caller's state or execute actions.
  """

  alias Orbital.MissionAnalysis.{Evaluation, Request}
  alias Orbital.Foundation.StateVector

  @doc "Stable artifact identifier of this mission model (lower_snake, dotted); never a module name."
  @callback id() :: String.t()
  @callback capabilities() :: map()
  @callback prepare(Request.t(), map(), term()) :: {:ok, term(), map()} | {:error, term()}
  @callback pointing_law(term(), map()) :: Orbital.Attitude.Law.t()
  @callback evaluate_attitude(StateVector.t(), StateVector.t() | nil, term(), map()) ::
              {:ok, Evaluation.t()} | {:error, term()}
  @doc """
  Opt in to independent pointing replay on a local worker. The prepared session
  must be portable between processes. Pointing must be pure, deterministic,
  and must not debit additional planning callbacks.
  """
  @callback replay_safe_pointing?(term()) :: boolean()
  @callback activity_mode(map(), term()) ::
              {:ok, Orbital.MissionAnalysis.Path.Result.t()} | {:error, term()}
  @doc "Optional complete named scalar conditions for conservative opportunity search on the supplied source."
  @callback opportunity_functions(term(), term(), number()) :: {:ok, [term()]} | {:error, term()}

  @doc """
  Optional key under which requests share one opportunity search.

  Requests whose models return an equal non-nil key (and carry no activity segment)
  have identical opportunities, so only the first is searched. Return nil when the
  request's search depends on anything the key omits. Honoured only for a
  deterministic environment provider and without window refinement.
  """
  @callback shared_search_key(Request.t()) :: term() | nil

  @doc "Optional `Orbital.MissionAnalysis.PairScreen` implementation for this model."
  @callback pair_screen() :: module()

  @doc "Initial scan only. Return one evaluation per ordered state/lookback pair (at most 32); the runner validates the rows."
  @callback evaluate_batch([{StateVector.t(), StateVector.t() | nil}], term()) ::
              {:ok, [Evaluation.t()]} | {:error, term()}

  @doc """
  Optional scalar counterpart to the initial scan batch. Return the same checks
  and metrics as `evaluate/3` before normalization. The opportunity adapter
  validates each row before exposing it to margin functions or endpoint audits.
  """
  @callback evaluate_raw(StateVector.t(), StateVector.t() | nil, term()) ::
              {:ok, Evaluation.t()} | {:error, term()}

  @doc "Compact search returns a complete observation function, scalar constraints, a check lookup an evidence decoder and ordered failed check IDs."
  @callback compact_opportunity(term(), term(), number(), boolean()) ::
              {:ok, struct(), [struct()], function(), function(), function()} | {:error, term()}

  @doc "Validate payload hardware independently of a target or scene."
  @callback payload!(map()) :: term()
  @doc "Always-on mode loads added to the bus, in W and bit/s."
  @callback idle_parameters(map()) :: map()
  @doc "Mode increments above idle for this request, in W and bit/s."
  @callback activity_parameters(Request.t(), map()) :: map()

  @doc "Optional conservative surface discovery adapter."
  @callback discovery() :: module()
  @doc "Catalog-enabled models declare hardware facts, design units and runtime conditions together."
  @callback fidelity_declaration() :: map()
  @callback design_parameters() :: %{String.t() => String.t()}
  @callback operating_conditions() :: [String.t()]
  @callback site_service(Request.t()) :: map()
  @callback contributions([StateVector.t()], term()) ::
              {:ok, [{number(), list()}]} | {:error, term()}
  @doc "Fixed information rate and evidence for a schedulable RF operating point."
  @callback contact_rate(term()) :: number()
  @callback contact_sample(StateVector.t(), term(), map()) :: map() | :ineligible
  @optional_callbacks contact_rate: 1,
                      contact_sample: 3,
                      site_service: 1,
                      contributions: 2,
                      discovery: 0,
                      fidelity_declaration: 0,
                      design_parameters: 0,
                      operating_conditions: 0,
                      payload!: 1,
                      idle_parameters: 1,
                      activity_parameters: 2,
                      compact_opportunity: 4,
                      evaluate_raw: 3,
                      evaluate_batch: 2,
                      pointing_law: 2,
                      evaluate_attitude: 4,
                      replay_safe_pointing?: 1,
                      activity_mode: 2,
                      opportunity_functions: 3,
                      shared_search_key: 1,
                      pair_screen: 0

  @callback evaluate(StateVector.t(), StateVector.t() | nil, term()) ::
              {:ok, Evaluation.t()} | {:error, term()}
end

defmodule Orbital.MissionAnalysis.Evaluation do
  @moduledoc """
  Sample-level feasibility checks and predicted outcomes, in explicit units.

  Checks are maps containing a string `id` and boolean `passed`; other fields
  can record thresholds and measured values. Optional signed numeric margins
  carry explicit units and comparison direction; unknown margins are null.
  Positive margins indicate headroom, not a robustness or uncertainty guarantee. Every check must pass for a sample
  to be eligible. Metrics and checks must be JSON-safe after normalization.
  """

  alias Orbital.Artifact.JsonSafety

  @enforce_keys [:checks, :metrics]
  defstruct [:checks, :metrics]
  @type t :: %__MODULE__{checks: [map()], metrics: map()}

  def new!(checks, metrics) when is_list(checks) and is_map(metrics) do
    checks = JsonSafety.normalize_input!(checks, "mission checks")
    metrics = JsonSafety.normalize_input!(metrics, "mission metrics")

    unless checks != [] and
             Enum.all?(checks, fn check ->
               is_map(check) and is_binary(check["id"]) and check["id"] != "" and
                 is_boolean(check["passed"])
             end) do
      raise ArgumentError, "evaluations require nonempty named boolean checks"
    end

    Enum.each(checks, fn check ->
      if Enum.any?(~w(margin margin_unit margin_comparison), &Map.has_key?(check, &1)) do
        unless Map.has_key?(check, "margin") and is_binary(check["margin_unit"]) and
                 byte_size(check["margin_unit"]) in 1..64 and
                 check["margin_comparison"] in ~w(min strict_min max),
               do: raise(ArgumentError, "margins require a value, unit and comparison")

        unless check["margin"] == :null,
          do:
            Orbital.Foundation.Arguments.number!(
              check["margin"],
              "constraint margin",
              -1.0e30,
              1.0e30
            )
      end
    end)

    ids = Enum.map(checks, & &1["id"])

    if length(ids) != length(Enum.uniq(ids)),
      do: raise(ArgumentError, "duplicate mission check IDs")

    %__MODULE__{checks: checks, metrics: metrics}
  end

  def feasible?(%__MODULE__{checks: checks}), do: Enum.all?(checks, & &1["passed"])
end
