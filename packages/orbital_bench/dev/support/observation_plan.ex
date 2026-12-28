defmodule Orbital.Bench.ObservationPlan do
  @moduledoc false
  alias Orbital.Foundation.Epoch
  alias Orbital.Resources.{ShadowFrame, ShadowStudy}

  @second 1_000_000_000
  @start 820_929_600

  defp gps(seconds) do
    %{seconds: s, femtoseconds: 0} = Epoch.new!(@start + seconds, :utc) |> Epoch.convert!(:gps)
    s * @second
  end

  def row(second) do
    {rows, _} = ShadowStudy.load()
    base = Enum.find(rows, &(&1["id"] == "nominal"))
    origin = gps(0)
    now = gps(second) - origin

    windows =
      for {key, t} <- [{"not_before", 290}, {"start", 360}, {"end", 390}, {"expiry", 400}],
          into: %{},
          do: {key, gps(t) - origin}

    # Explicit simulated measurements, independent of the evaluator's true resources.
    view =
      %{
        "mode" => "nominal",
        "payload" => true,
        "approval" => ["approved", "approved"],
        "floor" => 7,
        "suppressed" => false,
        "conditions" => "clear",
        "now" => [now, now],
        "horizon" => 420 * @second,
        "battery" => [49000, 51000],
        "recorder" => [49_000_000, 51_000_000],
        "error" => 0,
        "speed" => 0,
        "growth" => 0,
        "pointing" => nil
      }

    %{
      base
      | "grant" => Map.merge(base["grant"], windows),
        "view" => view,
        "samples" => Map.new(ShadowStudy.channels(), &{&1, now - @second}),
        "truth" => Map.put(base["truth"], "now", now),
        "gate" => if(second < 360, do: "defer", else: "execute")
    }
  end

  def moving(second) do
    base = row(second)
    table = Map.put(base["params"], "digest", "nadir-table")

    grant =
      Map.merge(base["grant"], %{
        "tracking" => 45_000,
        "id" => "nadir",
        "digest" => "nadir-grant",
        "table" => table["digest"]
      })

    %{base | "grant" => grant, "params" => table}
  end

  def moving_bytes do
    <<gps(0)::little-signed-64, ShadowFrame.encode(moving(300))::binary,
      ShadowFrame.encode(moving(360))::binary>>
  end

  def candidate(second) do
    base = row(second)
    table = Map.merge(base["params"], %{"pointing" => 15_000, "digest" => "estimate-table"})

    grant =
      Map.merge(base["grant"], %{
        "pointing" => 15_000,
        "id" => "estimate",
        "digest" => "estimate-grant",
        "table" => table["digest"]
      })

    %{base | "grant" => grant, "params" => table}
  end

  def candidate_bytes do
    <<gps(0)::little-signed-64, ShadowFrame.encode(candidate(300))::binary,
      ShadowFrame.encode(candidate(360))::binary>>
  end

  def bytes do
    <<gps(0)::little-signed-64, ShadowFrame.encode(row(300))::binary,
      ShadowFrame.encode(row(360))::binary>>
  end
end
