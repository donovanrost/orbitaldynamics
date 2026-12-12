defmodule Orbital.Astro.Environment.NRLMSISE00NativeTest do
  use ExUnit.Case, async: false
  alias Orbital.Astro.Environment.NRLMSISE00, as: Model
  @library Path.expand("native/msis/target/release/liborbital_msis")

  if not File.exists?(@library <> ".so"),
    do: @moduletag(skip: "build native/msis to check Rust density")

  setup_all do
    unless Model.Native.available?(), do: :ok = Model.Native.load(@library)
    :ok
  end

  test "daily and storm mode agree across altitude cutoffs and frozen derivative probes" do
    :rand.seed(:exsss, {17, 23, 41})
    thresholds = [0, 32.5, 62.5, 72.5, 120, 160, 200, 240, 250, 300, 320, 450, 1000]

    for i <- 1..5000 do
      branch =
        if i <= 1000,
          do: Enum.at(thresholds, rem(i, length(thresholds))),
          else: :rand.uniform() * 1000

      z =
        if rem(i, 3) == 0,
          do: branch,
          else: max(0, min(1000, branch + if(rem(i, 3) == 1, do: -0.001, else: 0.001)))

      ap =
        if rem(i, 2) == 0,
          do: :rand.uniform(400),
          else: List.to_tuple(for _ <- 1..7, do: :rand.uniform(400))

      args = [
        :rand.uniform(365),
        :rand.uniform() * 86400,
        z,
        :rand.uniform() * 180 - 90,
        :rand.uniform() * 360 - 180,
        :rand.uniform() * 24,
        65 + :rand.uniform() * 235,
        65 + :rand.uniform() * 235,
        ap,
        branch
      ]

      actual = apply(Model.Native, :density, args)

      case apply(Model, :density, args) do
        {:error, _} = error -> assert error == actual
        density -> assert_in_delta actual / density, 1.0, 1.0e-14
      end
    end
  end
end
