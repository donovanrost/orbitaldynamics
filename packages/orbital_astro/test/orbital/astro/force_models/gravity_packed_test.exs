defmodule Orbital.Astro.ForceModels.GravityPackedTest do
  use ExUnit.Case, async: false
  alias Orbital.Astro.ForceModels.GravityField.Kernel, as: FieldKernel
  alias Orbital.Astro.ForceModels.GravityField.Native

  @dir Path.expand("../../../fixtures/gravity", __DIR__)
  Code.require_file("../../../dev/static_gravity_fixture.exs", @dir)
  @library "native/gravity_field/target/release/liborbital_gravity_field"

  test "complete Elixir triangles match the shared binary64 results" do
    assert StaticGravityFixture.rows(FieldKernel) == File.read!(Path.join(@dir, "static.txt"))
  end

  unless File.exists?(@library <> ".so") do
    @tag skip: "build native/gravity_field first"
  end

  @tag :integration
  test "native channels match the shared results through both schedulers" do
    unless Native.available?(), do: assert(:ok == Native.load(@library))
    assert StaticGravityFixture.rows(Native) == File.read!(Path.join(@dir, "static.txt"))
    pos = {6800.0, 1050.0, -720.0}

    for {mode, small, extra} <- [
          {:acceleration, :acceleration_small, 1},
          {:partials, :partials_small, 2}
        ],
        degree <- [122, 123] do
      packed =
        FieldKernel.prepare(
          %{{0, 0} => {1.0, 0.0}},
          degree - extra,
          0,
          6378.1363,
          398_600.4415,
          mode
        )
        |> Native.pack()

      {bytes, ^degree, ^extra, r} = packed[mode]
      args = [bytes, degree, extra, r, pos]
      expected = apply(Native, mode, args)
      assert apply(Native, mode, [packed, pos]) == expected

      if degree == 122 do
        assert apply(Native, small, args) == expected
      else
        assert_raise ArgumentError, fn -> apply(Native, small, args) end
      end

      assert_raise ArgumentError, fn -> apply(Native, mode, [bytes, degree, extra, 0.0, pos]) end

      assert {:error, {:invalid_state, :position_km}} =
               apply(Native, mode, [packed, {1.0e308, 0.0, 0.0}])

      assert {:error, {:invalid_state, :position_km}} =
               apply(Native, mode, [%{mode => {<<>>, degree, extra, r}}, pos])
    end
  end
end
