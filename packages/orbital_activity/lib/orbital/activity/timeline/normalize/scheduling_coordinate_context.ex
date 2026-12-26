defmodule Orbital.Activity.Timeline.Normalize.SchedulingCoordinateContext do
  @moduledoc false

  require Orbital.Activity.Timeline.Sparse, as: Sparse

  def timing(activity) do
    Sparse.map(%{
      "starts_at_s" => Orbital.Activity.Timeline.Normalize.TimingPolicy.start(activity),
      "ends_at_s" => Orbital.Activity.Timeline.Normalize.TimingPolicy.end_time(activity),
      "duration_s" => Orbital.Activity.Timeline.Normalize.TimingPolicy.duration(activity),
      "target_id" => activity["target_id"]
    })
  end

  def source_window(activity) do
    Sparse.map(%{
      "source_window_id" =>
        Orbital.Activity.Timeline.Normalize.IdentityPolicy.source_window_id(activity),
      "source_window_type" =>
        Orbital.Activity.Timeline.Normalize.IdentityPolicy.source_window_type(activity)
    })
  end
end
