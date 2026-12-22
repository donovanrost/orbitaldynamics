defmodule Orbital.Reflector.Models.Illumination.Discovery do
  @behaviour Orbital.MissionAnalysis.Discovery
  alias Orbital.Reflector.Models.Illumination.Discovery.{
    CoarseIllumination,
    SiteDarkness,
    NativeIntervals
  }

  alias Orbital.MissionAnalysis.Discovery.Blocks
  defdelegate prepare(assets, requests, scene, rate), to: SiteDarkness, as: :build
  def native, do: NativeIntervals

  def filter(%{min_irradiance: _, target: target} = session, context) do
    key = SiteDarkness.key(target.latitude_deg, target.longitude_deg, session.max_sun_elevation)
    night = context[key]
    predicate = CoarseIllumination.predicate(session)
    fn levels, spans -> Blocks.filter(levels, SiteDarkness.intersect(spans, night), predicate) end
  end

  def filter(_, _), do: nil
end
