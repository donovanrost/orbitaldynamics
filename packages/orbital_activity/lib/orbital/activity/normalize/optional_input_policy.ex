defmodule Orbital.Activity.Normalize.OptionalInputPolicy do
  @moduledoc false

  def convert(nil), do: nil
  def convert(activity), do: Orbital.Activity.Normalize.activity_to_map(activity)
end
