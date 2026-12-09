defmodule Orbital.Astro.PredictionSupportTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.EarthOrientation.Series
  alias Orbital.Foundation.Epoch

  defp tai(day) do
    Epoch.new!((day - 51544.5) * 86400, :utc)
    |> Epoch.convert!(:tai)
    |> Map.fetch!(:seconds_since_j2000)
  end

  test "counts derived LOD dependencies at exact nodes and deduplicates overlapping supports" do
    {:ok, s} = Series.parse(File.read!("test/fixtures/earth_orientation/prediction.txt"))
    t = tai(61377)
    assert {:ok, g} = Series.prediction_support(s, [{t, t}])
    assert g.ut1.count == 0
    assert g.lod == %{count: 1, max_lead_days: 0.0}
    assert {:ok, _, %{status: %{lod_source: :mixed}}} = Series.sample(s, Epoch.new!(t, :tai))

    assert {:ok, g} =
             Series.prediction_support(s, [{t, tai(61378.25)}, {tai(61378.5), tai(61379.25)}])

    assert g.ut1 == %{count: 3, max_lead_days: 1.25}
    assert g.lod == g.ut1
    assert {:ok, g} = Series.prediction_support(s, [{tai(s.last_mjd), tai(s.last_mjd)}])
    assert g.ut1.count == 1
    assert g.lod.count == 2
  end

  test "disjoint spans omit predictions only in the gap" do
    bytes = File.read!("test/fixtures/earth_orientation/prediction.txt")
    rows = bytes |> String.split("\n", trim: true) |> Enum.take(6)

    synthetic =
      rows
      |> Enum.with_index()
      |> Enum.map_join("\n", fn {row, i} ->
        <<prefix::binary-size(57), _, rest::binary>> = row
        prefix <> if(i == 2, do: "P", else: "I") <> rest
      end)

    {:ok, s} = Series.parse(synthetic)
    day = s.first_mjd

    assert {:ok, g} =
             Series.prediction_support(s, [{tai(day), tai(day + 1)}, {tai(day + 3), tai(day + 5)}])

    assert g.ut1.count == 0

    assert {:ok, g} =
             Series.prediction_support(s, [
               {tai(day + 1), tai(day + 2.5)},
               {tai(day + 4), tai(day + 5)}
             ])

    assert g.ut1 == %{count: 1, max_lead_days: 0.5}
  end

  test "union assessment agrees with direct queries across Bulletin A quality transitions" do
    {:ok, s} = Series.parse(File.read!("priv/reference_data/finals2000A.daily"))
    :rand.seed(:exsss, {3, 9, 12})

    for _ <- 1..80 do
      first =
        s.first_mjd + :rand.uniform(s.last_mjd - s.first_mjd - 4) + (:rand.uniform(4) - 1) / 4

      last = first + :rand.uniform(12) / 4
      assert {:ok, g} = Series.prediction_support(s, [{tai(first), tai(last)}])

      statuses =
        for i <- 0..round((last - first) * 4) do
          {:ok, _, sample} = Series.sample(s, Epoch.new!(tai(first + i / 4), :tai))
          # An absent celestial-pole endpoint masks the interpolated status even
          # when the opposite endpoint contributes a predicted value.
          {a, b} = sample.bracket_mjd

          pole_predicted =
            Enum.any?(a..b, fn day ->
              {:ok, _, node} = Series.sample(s, Epoch.new!(tai(day), :tai))
              node.status.celestial_pole == :predicted
            end)

          Map.put(
            sample.status,
            :celestial_pole,
            if(pole_predicted, do: :predicted, else: :observed)
          )
        end

      for group <- [:ut1, :polar_motion, :celestial_pole, :lod] do
        key = if group == :lod, do: :lod_source, else: group

        assert g[group].count > 0 == Enum.any?(statuses, &(&1[key] in [:mixed, :predicted])),
               inspect({group, first, last, g[group], statuses})
      end
    end
  end
end
