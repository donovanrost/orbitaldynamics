defmodule Orbital.Activity.Normalize.SchedulingCoordinateContext do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  def timing(activity) do
    %{
      "starts_at_s" => Orbital.Activity.Normalize.TimingPolicy.start(activity),
      "ends_at_s" => Orbital.Activity.Normalize.TimingPolicy.end_time(activity),
      "duration_s" => Orbital.Activity.Normalize.TimingPolicy.duration(activity),
      "target_id" => activity["target_id"]
    }
    |> Encoding.compact_map()
  end

  def source_window(activity) do
    %{
      "source_window_id" =>
        Orbital.Activity.Normalize.IdentityPolicy.source_window_id(activity),
      "source_window_type" =>
        Orbital.Activity.Normalize.IdentityPolicy.source_window_type(activity)
    }
    |> Encoding.compact_map()
  end
end
