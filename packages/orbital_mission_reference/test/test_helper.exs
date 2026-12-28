# Fleet cases already run parallel discovery and replay workers. Keep one
# concurrent module per online scheduler so those workers can make progress.
ExUnit.start(exclude: [:integration], max_cases: System.schedulers_online())

defmodule Orbital.MissionReference.FleetReplay do
  @moduledoc false

  # On small hosts the largest discovery tests compete with the two full-day
  # replays. Wider hosts have enough capacity to run discovery alongside them.
  def discovery_group do
    if System.schedulers_online() <= 4, do: :fleet_day_replay
  end
end

Code.require_file("../../../tools/test_support/portable_artifact.exs", __DIR__)
