defmodule Orbital.Resources.ShadowReplayTest do
  use ExUnit.Case, async: true
  alias Orbital.Resources.{ShadowFrame, ShadowStudy}
  @path Path.expand("../../fixtures/shadow_observation/replay.bin", __DIR__)

  test "offline records match the view and independent hand labels" do
    {rows, _} = ShadowStudy.load()
    assert length(rows) == 100
    data = Enum.map_join(rows, &ShadowFrame.record/1)
    if System.get_env("UPDATE_SHADOW") == "1", do: File.write!(@path, data)

    assert File.read(@path) == {:ok, data},
           "Review fixture changes and regenerate with UPDATE_SHADOW=1"
  end
end
