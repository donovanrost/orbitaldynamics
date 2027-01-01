defmodule Orbital.Resources.ProjectionBindingTest do
  use ExUnit.Case, async: true
  alias Orbital.Resources.Native

  test "the scheduler boundary and malformed histories are checked before replay" do
    initial = {1.0, 2.0, nil, nil, nil}
    step = <<0.0::float-native, 0.0::float-native, -1.0::float-native>>
    input = :binary.copy(step, 256)
    assert Native.project(initial, input) === Native.project_dirty(initial, input)
    assert_raise ArgumentError, fn -> Native.project(initial, input <> step) end
    assert_raise ArgumentError, fn -> Native.project_dirty(initial, <<0>>) end
    assert_raise ArgumentError, fn -> Native.project(initial, <<-1.0::float-native, 0::128>>) end

    {prefix, +0.0, nil} = Native.project(initial, step)
    assert {^prefix, nil, 1} = Native.project(initial, step <> <<1.0e302::float-native, 0::128>>)

    assert_raise ArithmeticError, fn ->
      Native.project(initial, <<0x7FF0000000000000::native-64, 0::128>>)
    end
  end
end
