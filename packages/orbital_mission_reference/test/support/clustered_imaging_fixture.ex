defmodule Orbital.MissionReference.ClusteredImagingFixture do
  @moduledoc false
  def transform(m, s) do
    camera =
      Orbital.MissionReference.ReferenceMission.load!("priv/studies/reference_imaging.json")[
        "assets"
      ]
      |> hd()
      |> get_in(["payloads", "imaging"])

    assets = Enum.map(m["assets"], &Map.put(&1, "payloads", %{"imaging" => camera}))

    requests =
      Enum.map(m["requests"], fn r ->
        %{
          r
          | "model" => "imaging",
            "activity_type" => "image",
            "parameters" => %{
              "minimum_elevation_deg" => 10,
              "minimum_target_sun_elevation_deg" => -90
            }
        }
      end)

    study =
      Enum.reduce(assets, s, fn %{"id" => id}, acc ->
        pointing = acc["attitude"]["assets"][id]["pointing_configurations"]["illumination"]

        acc
        |> put_in(["attitude", "assets", id, "pointing_configurations"], %{"imaging" => pointing})
        |> put_in(["path_constraints", "assets", id, "rules"], [])
        |> put_in(
          ["path_constraints", "assets", id, "modes", "reflecting", "imaging_behavior"],
          "enabled"
        )
      end)

    {%{m | "assets" => assets, "requests" => requests}, study}
  end
end
