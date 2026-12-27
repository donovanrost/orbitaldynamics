defmodule Orbital.Attitude.DynamicsBaselineTest do
  use ExUnit.Case, async: true
  alias Orbital.Attitude.Baseline.Corpus
  alias Orbital.Attitude.Dynamics
  alias Orbital.Foundation.Quaternion

  test "frozen scenarios reproduce the scientific fields and discrete outcomes" do
    cases = Corpus.cases()
    files = Path.wildcard(Path.join(Path.dirname(Corpus.path(:tie)), "*.json"))
    assert Enum.sort(files) == Enum.sort(for {name, _} <- cases, do: Corpus.path(name))

    for {name, _} = entry <- cases do
      expected = Corpus.path(name) |> File.read!() |> :json.decode()
      actual = Corpus.record(entry)
      assert actual == Corpus.record(entry), "non-repeatable #{name}"
      compare(actual, expected, [name])
    end
  end

  test "profile and history strides include the exact endpoint for passive and partial holds" do
    for {name, {model, initial, opts}} <- Corpus.cases(),
        name in [:free, :gyrostat, :bias, :tiny, :reversal, :capacity, :tie] do
      assert {:ok, r} = Dynamics.propagate(model, initial, opts)
      [%{spans: spans}] = r.profile.segments
      assert byte_size(spans) == 64 * r.count
      assert byte_size(r.history) == 8 * (31 + 3 * length(model.wheels)) * r.count
      epochs = for <<t::float-native, _::binary-size(56) <- spans>>, do: t
      assert epochs == Enum.to_list(0..(r.count - 2)) ++ [opts[:duration_s]]
      last = Dynamics.Result.at(r, r.count - 1)
      assert last.wheel_momentum_nms == r.final_state.wheel_momentum_nms
    end
  end

  defp compare(a, b, ["quaternion" | _] = path) do
    for q <- [a, b] do
      assert abs(Enum.sum(Enum.map(q, &(&1 * &1))) - 1) <= 2.0e-12, inspect(path)
    end

    if "input" in path or "guidance" in path do
      assert Enum.zip_with(a, b, &*/2) |> Enum.sum() > 0, inspect(path)
    end

    error = Quaternion.distance_deg(List.to_tuple(a), List.to_tuple(b)) * :math.pi() / 180
    assert error <= 1.0e-10, inspect({path, error})
  end

  defp compare(a, b, [field | _]) when field in ["sha256", "accepted", "rejected", "rhs"] do
    if System.get_env("ATTITUDE_EXACT") == "1", do: assert(a === b)
  end

  defp compare(a, b, path) when is_map(b) do
    assert Enum.sort(Map.keys(a)) == Enum.sort(Map.keys(b)), inspect(path)
    for {key, value} <- b, do: compare(Map.fetch!(a, key), value, [key | path])
  end

  defp compare(a, b, [field | _] = path)
       when is_list(b) and field not in ["momentum", "torque", "envelope"] do
    assert length(a) == length(b), inspect(path)
    for {{x, y}, i} <- Enum.with_index(Enum.zip(a, b)), do: compare(x, y, [field, i | tl(path)])
  end

  defp compare(a, b, [field | _] = path) when is_float(b) and field != "epoch_s" do
    floor =
      cond do
        String.ends_with?(field, "_nm") -> 1.0e-11
        String.ends_with?(field, ["deg_s", "deg", "deg_s2"]) -> 1.0e-8
        field == "wheel_speed_rad_s" -> 1.0e-7
        field in ["norm_defect", "max_norm_defect"] -> 1.0e-12
        true -> 1.0e-10
      end

    assert_in_delta a, b, floor + 1.0e-9 * abs(b), inspect(path)
  end

  defp compare(a, b, path), do: assert(a === b, inspect({path, a, b}))
end
