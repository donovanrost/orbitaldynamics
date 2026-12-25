defmodule Orbital.Ccsds.Oem.Collector do
  @moduledoc false
  alias Orbital.Ccsds.Oem
  alias Oem.{History, Segment}

  def event({:header, h}, _), do: %Oem{header: h}

  def event({:segment, _, meta, comments}, msg) do
    notes = if comments == [], do: %{}, else: %{metadata: comments}
    {msg, %Segment{metadata: meta, comments: notes}, [], [], []}
  end

  def event({:states, _, batch}, {m, s, rows, covs, notes}),
    do: {m, s, [batch | rows], covs, notes}

  def event({:covariances, _, batch}, {m, s, rows, covs, notes}),
    do: {m, s, rows, [batch | covs], notes}

  def event({:comments, _, group}, {m, s, rows, covs, notes}),
    do: {m, s, rows, covs, Enum.reverse(group, notes)}

  def event({:segment_end, _}, {m, s, rows, covs, notes}) do
    s = if notes == [], do: s, else: put_in(s.comments[:samples], Enum.reverse(notes))

    s = %{
      s
      | states: History.new(:states, s.metadata, rows),
        covariances: History.new(:covariances, s.metadata, covs)
    }

    %{m | segments: [s | m.segments]}
  end

  def finish(m), do: %{m | segments: Enum.reverse(m.segments)}
end
