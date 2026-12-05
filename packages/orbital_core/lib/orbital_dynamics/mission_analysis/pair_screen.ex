defmodule OrbitalDynamics.MissionAnalysis.PairScreen do
  @moduledoc """
  Cheap rejection of asset/request pairs before any model evaluation.

  A `Model` may declare `pair_screen/0` returning a module implementing this
  behaviour. With `screen_pairs: true` and compact sampled discovery, the engine
  calls `prepare/2` once per asset and screen module, then `reject/3` per request.
  A rejection must be a proof that the full model evaluation finds no eligible
  sample; it returns the evidence recorded in place of the evaluation.
  """

  @doc "Per-asset geometry for `reject/3`, or nil when the asset or context is not screenable."
  @callback prepare(asset :: struct(), context :: term()) :: term() | nil

  @doc "Evidence that `request` has no eligible sample, or nil."
  @callback reject(geometry :: term(), request :: struct(), max_sample_gap_s :: number()) ::
              map() | nil

  @doc "The screen module a request's model declares, or nil."
  def module_for(%{model: model}) when is_atom(model) do
    if Code.ensure_loaded?(model) and function_exported?(model, :pair_screen, 0),
      do: model.pair_screen()
  end

  def module_for(_request), do: nil

  @doc "Prepares every distinct screen the requests use for one asset: `%{module => geometry}`."
  def prepare_all(asset, requests, context) do
    requests
    |> Enum.map(&module_for/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Map.new(&{&1, &1.prepare(asset, context)})
  end

  @doc "Rejection evidence for one request given `prepare_all/3` geometry (nil when unscreened), or nil."
  def reject(nil, _request, _gap), do: nil

  def reject(geometry, request, gap) do
    case module_for(request) do
      nil -> nil
      module -> module.reject(Map.get(geometry, module), request, gap)
    end
  end
end
