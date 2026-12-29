defmodule Orbital.Optimization.LocalSearch.Feasibility do
  @moduledoc """
  Pluggable feasibility evaluation for `Orbital.Optimization.LocalSearch`.

  Local search passes `feasibility: {module, config}` to an implementation of
  this behaviour. The implementation validates its configuration once, then
  decides for each scored alternative whether it may be ranked. Infeasible
  alternatives stay in the result, unranked, with their evaluation attached.
  """

  @typedoc "Prepared configuration returned by `c:prepare/2`."
  @type state :: term()

  @doc "Validates `config` against the scored alternatives. Raises `ArgumentError` when invalid."
  @callback prepare(config :: term(), alternatives :: [map()]) :: state()

  @doc """
  Evaluates one scored alternative. The returned map must contain a boolean
  `"eligible"`; it is attached to the alternative as `"candidate_feasibility"`.
  """
  @callback evaluate(alternative :: map(), state()) :: map()

  @doc """
  Optional ordered equivalent of mapping `evaluate/2` over all scored alternatives.
  Return exactly one evaluation per input and preserve the first error.
  """
  @callback evaluate_batch([map()], state()) :: [map()]
  @optional_callbacks evaluate_batch: 2

  @doc "Short mode name, such as `\"hard\"`, used in result fields and explanations."
  @callback mode() :: String.t()

  @doc "Extra result fields describing the evaluation and its outcome."
  @callback result_fields(
              state(),
              selected :: map() | nil,
              eligible_count :: non_neg_integer(),
              infeasible_count :: non_neg_integer()
            ) :: map()

  @doc "Model limits of the combined search, given the limits of search without feasibility."
  @callback model_limits(search_limits :: [String.t()]) :: [String.t()]

  @doc "Extra assumptions recorded in the search result."
  @callback assumptions(state()) :: map()
end
