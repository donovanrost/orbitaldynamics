defmodule Orbital.Activity.Timeline.Normalize.OptionalInputPolicy do
  @moduledoc false

  def convert(nil), do: nil
  def convert(activity), do: Orbital.Activity.Timeline.Normalize.activity_to_map(activity)
end
