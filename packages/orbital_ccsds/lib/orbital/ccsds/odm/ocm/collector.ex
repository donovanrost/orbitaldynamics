defmodule Orbital.Ccsds.Ocm.Collector do
  @moduledoc false
  alias Orbital.Ccsds.{Ocm, Ocm.History}
  @keys %{trajectory: :trajectories, covariance: :covariances, maneuver: :maneuvers}
  def event({:header, h}, _), do: %Ocm{header: h}
  def event({:metadata, b}, msg), do: %{msg | metadata: b.fields, comments: b.comments}
  def event({kind, b}, msg), do: Map.replace!(msg, kind, b)
  def event({:history_start, _, _, block}, msg), do: {msg, block, []}
  def event({:rows, :maneuver, _, rows}, {msg, b, batches}), do: {msg, b, [rows | batches]}
  def event({:rows, _, _, rows}, {msg, b, batches}), do: {msg, b, [History.pack(rows) | batches]}

  def event({:history_end, kind, _, count}, {msg, b, batches}) do
    batches = Enum.reverse(batches)

    rows =
      if kind == :maneuver,
        do: List.flatten(batches),
        else: %History{batches: batches, count: count}

    Map.update!(msg, @keys[kind], &[%{b | rows: rows} | &1])
  end

  def finish(msg),
    do:
      Enum.reduce(
        Map.values(@keys),
        msg,
        &Map.update!(&2, &1, fn blocks -> Enum.reverse(blocks) end)
      )
end
