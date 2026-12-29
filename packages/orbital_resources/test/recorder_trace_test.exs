defmodule Orbital.Resources.RecorderTraceTest do
  use ExUnit.Case, async: true
  alias Orbital.Resources.ResourceStateTrace

  test "ordered, ignored, invalid, link-limited and sub-ULP rows retain complete trace identity" do
    for [rows, initial, expected] <-
          :json.decode(File.read!("test/fixtures/recorder_traces.json")) do
      assert ResourceStateTrace.trace(rows, initial) === expected
    end
  end
end
