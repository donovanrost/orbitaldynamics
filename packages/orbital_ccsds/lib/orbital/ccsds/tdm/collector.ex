defmodule Orbital.Ccsds.Tdm.Collector do
  @moduledoc false
  # The first segment is the open one. Keep batches reversed until it closes.
  def event({:header, header}, _), do: {header, []}
  def event({:segment, _, segment}, {h, segments}), do: {h, [segment | segments]}

  def event({:observations, _, rows}, {h, [seg | rest]}),
    do: {h, [%{seg | observations: [rows | seg.observations]} | rest]}

  def event({:segment_end, _, data}, {h, [seg | rest]}) do
    comments = if data == [], do: seg.comments, else: Map.put(seg.comments, :data, data)
    rows = :lists.append(Enum.reverse(seg.observations))
    {h, [%{seg | observations: rows, comments: comments} | rest]}
  end

  def finish({header, segments}), do: {:tdm, header, Enum.reverse(segments)}
end
