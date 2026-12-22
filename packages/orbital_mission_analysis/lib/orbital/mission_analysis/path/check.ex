defmodule Orbital.MissionAnalysis.Path.Check do
  @moduledoc "Mission-owned path checks over sampled states, full orientations and explicit modes."
  @doc "Stable artifact identifier of this path check (lower_snake, dotted); never a module name."
  @callback id() :: String.t()
  @callback prepare(Orbital.MissionAnalysis.Asset.t(), term(), map()) ::
              {:ok, term(), map()} | {:error, term()}
  @callback evaluate(
              Orbital.Foundation.StateVector.t(),
              Orbital.Foundation.Pointing.t(),
              map(),
              term()
            ) ::
              {:ok, Orbital.MissionAnalysis.Path.Result.t()} | {:error, term()}

  @doc """
  Whether proved-interval evidence (see `Path.IntervalIndex`) may replace this
  check's evaluation under the given path mode. Defaults to true.
  """
  @callback interval_proof_applies?(mode :: map()) :: boolean()

  @doc """
  A key identifying this sample's result across rules and assets, or nil.

  Only checks whose result depends on nothing but the key may return one: the
  runner reuses a result already computed for an equal key within one horizon.
  Defaults to nil (never shared).
  """
  @callback shared_result_key(
              session :: term(),
              rule_id :: String.t(),
              Orbital.Foundation.StateVector.t(),
              Orbital.Foundation.Pointing.t()
            ) :: term() | nil

  @doc """
  Proved intervals over which this check's rules hold, as `{table, index_field, rows}` triples
  (see `Screening.interval_proofs/4`). Defaults to none.
  """
  @callback interval_proofs(cache :: map(), asset :: struct(), plan :: map(), mode :: term()) ::
              [{String.t(), String.t(), [map()]}]

  @doc "Assess a generated transition phase. A bounds-bearing supported proof may cover admitted samples in any mode. Legacy results supplement sampling."
  @callback phase_check(
              session :: term(),
              phase :: map(),
              origin :: number(),
              state_at :: function()
            ) ::
              {:continuous, String.t(), map()}
              | {:continuous, String.t()}
              | :sampled
              | {:error, term()}

  @doc "Whether this prepared session can assess a phase between samples."
  @callback phase_check_applies?(session :: term()) :: boolean()

  @doc "Return a domain check for samples eligible for phase proof reuse, or nil to keep sampling."
  @callback phase_admission(session :: term()) ::
              (Orbital.Foundation.StateVector.t(), Orbital.Foundation.Pointing.t() ->
                 :ok | :sampled | {:error, term()})
              | nil

  @callback fixed_mode_eligible?(map()) :: boolean()
  @doc "Evidence for a rule independent of state throughout a fixed mode, or nil."
  @callback fixed_mode_proof(term(), map(), struct(), struct()) :: map() | nil
  @doc "Verdict for one unproved extra rule during a fixed-attitude Earth-limb scan."
  @callback hold_verdict(term(), struct(), map()) :: :proved | :unknown | :scalar
  @optional_callbacks hold_verdict: 3,
                      fixed_mode_eligible?: 1,
                      fixed_mode_proof: 4,
                      phase_admission: 1,
                      phase_check_applies?: 1,
                      phase_check: 4,
                      interval_proof_applies?: 1,
                      shared_result_key: 4,
                      interval_proofs: 4

  @doc "Calls the optional `interval_proof_applies?/1` of `module`; true when it has none."
  def interval_proof_applies?(module, mode) do
    if function_exported?(module, :interval_proof_applies?, 1),
      do: module.interval_proof_applies?(mode),
      else: true
  end

  @doc "Calls the optional `interval_proofs/4` of `module`; nil when it has none."
  def interval_proofs(module, cache, asset, plan, mode) do
    if Code.ensure_loaded?(module) and function_exported?(module, :interval_proofs, 4),
      do: module.interval_proofs(cache, asset, plan, mode)
  end

  @doc "Calls the optional `shared_result_key/4` of `module`; nil when it has none."
  def shared_result_key(module, session, rule_id, state, point) do
    if function_exported?(module, :shared_result_key, 4),
      do: module.shared_result_key(session, rule_id, state, point),
      else: nil
  end
end

defmodule Orbital.MissionAnalysis.Path.Result do
  @moduledoc "Three-valued path evidence. Supported means only the declared check passed at that sample."
  alias Orbital.MissionAnalysis.{NativeData, Path.CheckResult}
  @enforce_keys [:checks, :metrics]
  defstruct @enforce_keys
  @type t :: %__MODULE__{checks: [CheckResult.t()], metrics: map()}

  @doc "Construct native callback data; the runner validates each fresh callback return."
  def build(checks, metrics) when is_list(checks) and is_map(metrics),
    do: %__MODULE__{checks: checks, metrics: metrics}

  def new!(checks, metrics),
    do: checks |> Enum.map(&CheckResult.build/1) |> build(metrics) |> validate!()

  @doc "Admit a fresh callback result without JSON conversion or rebuilding its contents."
  def validate!(%__MODULE__{checks: checks, metrics: metrics} = result)
      when is_list(checks) and is_map(metrics) do
    NativeData.container!(metrics, "result metrics")
    admit_checks(checks, MapSet.new(), 0)
    result
  end

  def validate!(_), do: raise(ArgumentError, "invalid native path/resource result")

  @doc "Validate the first callback and build a validator that reuses its ordered IDs and margin units."
  def validator_for!(result) do
    validate!(result)
    layout = Enum.map(result.checks, &{&1.id, &1.margin_unit})

    fn
      %__MODULE__{checks: checks, metrics: metrics} = next when is_map(metrics) ->
        NativeData.container!(metrics, "result metrics")
        unless validate_layout(checks, layout), do: admit_checks(checks, MapSet.new(), 0)
        next

      other ->
        validate!(other)
    end
  end

  defp validate_layout([], []), do: true

  defp validate_layout([%CheckResult{id: id, margin_unit: unit} = check | rest], [
         {id, unit} | layout
       ]) do
    CheckResult.validate_values!(check)
    validate_layout(rest, layout)
  end

  defp validate_layout(_, _), do: false

  defp admit_checks([], _, count) when count > 0, do: :ok

  defp admit_checks([%CheckResult{} = check | rest], ids, count) when count < 2048 do
    CheckResult.validate!(check)
    if MapSet.member?(ids, check.id), do: raise(ArgumentError, "duplicate path check IDs")
    admit_checks(rest, MapSet.put(ids, check.id), count + 1)
  end

  defp admit_checks(_, _, _),
    do:
      raise(
        ArgumentError,
        "path checks must be a nonempty proper list of at most 2048 native checks"
      )

  def outcome(%__MODULE__{checks: checks}) do
    cond do
      Enum.any?(checks, &(&1.status == :violated)) -> :violated
      Enum.any?(checks, &(&1.status == :unknown)) -> :unknown
      true -> :supported
    end
  end

  def status(result), do: result |> outcome() |> Atom.to_string()
end
