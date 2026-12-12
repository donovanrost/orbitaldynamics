defmodule Orbital.MissionAnalysis.Asset.Source do
  @moduledoc """
  An ordered, run-local spacecraft input for admitted discovery. Preparation runs
  on the reference host. Replay reads the prepared asset after its slot has opened.
  """
  alias Orbital.MissionAnalysis.Asset

  @enforce_keys [
    :id,
    :capabilities,
    :resource_budgets,
    :first_epoch,
    :last_epoch,
    :prepare,
    :fetch
  ]
  defstruct @enforce_keys

  def prepare!(%__MODULE__{} = source) do
    source.prepare.()
    asset = fetch!(source)
    Asset.validate_trajectory!(asset, source.first_epoch.scale)

    unless first_epoch(asset) == source.first_epoch and last_epoch(asset) == source.last_epoch,
      do: raise(ArgumentError, "prepared trajectory coverage changed")

    asset
  end

  def prepare!(%{id: _} = asset), do: asset

  def fetch!(%__MODULE__{} = source) do
    %Asset{id: id} = asset = source.fetch.()
    if id != source.id, do: raise(ArgumentError, "prepared spacecraft identity changed")
    %{asset | capabilities: source.capabilities}
  end

  def fetch!(%{id: _} = asset), do: asset

  def first_epoch(%__MODULE__{first_epoch: epoch}), do: epoch
  def first_epoch(%Asset{trajectory: trajectory}), do: hd(trajectory.states).epoch

  def last_epoch(%__MODULE__{last_epoch: epoch}), do: epoch
  def last_epoch(%Asset{trajectory: trajectory}), do: List.last(trajectory.states).epoch
end
