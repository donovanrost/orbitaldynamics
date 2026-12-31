defmodule Orbital.Contacts.NetworkNativeTest do
  use ExUnit.Case, async: true
  alias Orbital.Contacts.Network.Native

  @empty {"", "", "", ""}
  @policy {0.0, 0.0, 0.0, 0.0, 0.0}
  @span <<0.0::float-native, 2.0::float-native>>
  @link {{0, 1}, {0, 1}, false, @empty, @empty, 1.0, {@span, 1.0, 0.0}}

  defp session, do: Native.assign([@link], {2, [1, 1]}, @policy)

  test "batch and argument decoding precede consumption, supplied column checks follow it" do
    s = session()
    assert_raise ArgumentError, fn -> Native.advance(s, [], 0) end
    assert_raise ArgumentError, fn -> Native.advance(s, [:invalid], 1) end
    assert {[{0, [{+0.0, 2.0}]}], nil} = Native.advance(s, [], 1)
    assert {[], {_, 0, 0}} = Native.advance(s, [{@empty, @empty}], 1)
    assert_raise ArgumentError, fn -> Native.advance(s, [], 1) end

    for rows <- [[], [{put_elem(@empty, 0, "x"), @empty}], [{@empty, @empty}, {@empty, @empty}]] do
      s = session()
      {[_], nil} = Native.advance(s, [], 1)
      assert_raise ArgumentError, fn -> Native.advance(s, rows, 1) end
      assert_raise ArgumentError, fn -> Native.advance(s, [{@empty, @empty}], 1) end
    end
  end

  test "grid bounds include both brackets and retain the native column layout" do
    times = <<0.0::float-native, 1.0::float-native, 2.0::float-native, 3.0::float-native>>
    lights = <<5.0::float-native, 1.0::float-native, 2.0::float-native, 8.0::float-native>>

    assert {_, _, _, <<5.0::float-native, 2.0::float-native, 8.0::float-native>>} =
             Native.pack([{0.5, 1.0, 1.0}, {1.0, 2.0, 1.0}, {2.0, 2.5, 1.0}], times, lights)

    assert_raise ArgumentError, fn -> Native.pack([], times, "") end
    assert_raise ArgumentError, fn -> Native.pack([{0.0, 4.0, 1.0}], times, lights) end
  end

  test "invalid pools, support, segments and searches fail explicitly" do
    for link <- [
          put_elem(@link, 0, {0, 0}),
          put_elem(@link, 1, {0, 0}),
          put_elem(@link, 2, true),
          put_elem(@link, 6, {"x", 0.0, 0.0}),
          put_elem(@link, 5, -1.0)
        ] do
      assert_raise ArgumentError, fn -> Native.assign([link], {2, [1, 1]}, @policy) end
    end

    for {a, b, r, l} <- [{0, 3, 1, 0}, {1, 1, 1, 0}, {0, 2, 0, 0}, {0, 2, 1, -1}] do
      s = session()
      {[_], nil} = Native.advance(s, [], 1)
      cols = {<<a::float-native>>, <<b::float-native>>, <<r::float-native>>, <<l::float-native>>}
      assert_raise ArgumentError, fn -> Native.advance(s, [{cols, @empty}], 1) end
    end

    s = session()
    {[_], nil} = Native.advance(s, [], 1)
    {[], {p, _, _}} = Native.advance(s, [{@empty, @empty}], 1)
    assert_raise ArgumentError, fn -> Native.assigned(p, 0, 2) end
    assert_raise ArgumentError, fn -> Native.unresolved(p, 2, 1, 0.0) end
    assert_raise ArgumentError, fn -> Native.snapshots(p, @span, [1], [0], {false, 0.0, true}) end

    assert_raise ArgumentError, fn ->
      Native.snapshots(p, <<1.0::float-native, 0.0::float-native>>, [1], [0], {false, 0.0, false})
    end

    assert_raise ArgumentError, fn -> Native.deliver(p, [{0, [1], 0.0, 1, 0, 2.0}], 0.0) end
    assert_raise ArgumentError, fn -> Native.chain(p, [0], 0, 0.0, 1, 0.0) end
  end

  test "widest floor remains encoded when total latency overflows" do
    alias Orbital.Contacts.Network, as: N

    links = [
      N.link("ab", "a", "b", :optical, [{0, 1, 4, 1.0e308}]),
      N.link("bg", "b", "g", :rf, [{0, 1, 4, 1.0e308}])
    ]

    plan = N.assign(links, Map.new(~w(a b g), &{&1, %{optical: 1, rf: 1}}))
    result = N.snapshots(plan, [0], ["g"], sources: ["a"], metric: :widest)
    assert result.data == <<-1.0::float-native, 4.0::float-native, 0::128>>
    assert N.at(result, 0, "a") == nil
    assert N.path(plan, 0, "a", ["g"], metric: :widest) == nil
  end
end
