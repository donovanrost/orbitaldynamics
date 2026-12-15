defmodule Orbital.MissionReference.ConstellationScaling.Demand do
  @moduledoc false
  alias Orbital.Astro.Environment.{CachedEnvironment, SourceBoundProvider}
  alias Orbital.Astro.SphericalScene
  alias Orbital.Foundation.{Arguments, Ellipsoid, Epoch, Vector3}

  def windows(requests, epoch, per_site, hours) when hours in [1, 2] do
    {:ok, dataset} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())
    # J2000 UTC seconds start at noon. Longitude is positive east.
    utc_offset = wrapped(epoch + 43_200)
    width = hours * 3600
    sites = Enum.take_every(requests, per_site)

    centres =
      sites
      |> Enum.with_index()
      |> Enum.map(fn {q, site} ->
        target = q["target"]
        local_hour = if rem(site, 2) == 0, do: 19, else: 5
        wrapped(local_hour * 3600 - target["longitude_deg"] * 240 - utc_offset)
      end)
      |> List.to_tuple()

    dark =
      sites
      |> Enum.with_index()
      |> Enum.count(fn {q, i} ->
        {:ok, env} = CachedEnvironment.at(Epoch.new!(epoch + elem(centres, i), :utc), dataset)
        sun = SphericalScene.fixed(env, Arguments.unit!(env.sun_direction, "Sun direction"))
        up = Ellipsoid.normal(q["target"]["latitude_deg"], q["target"]["longitude_deg"])
        Vector3.dot(sun, up) <= :math.sin(-6 * :math.pi() / 180)
      end)

    rows =
      requests
      |> Enum.with_index()
      |> Enum.flat_map(fn {q, index} ->
        centre = elem(centres, div(index, per_site))
        start = wrapped(centre - width / 2)
        stop = start + width

        pieces =
          if stop > 86_400,
            do: [{start, 86_400, ""}, {0, stop - 86_400, "-wrap"}],
            else: [{start, stop, ""}]

        for {left, right, suffix} <- pieces, right - left >= q["duration_s"] do
          {%{
             q
             | "id" => q["id"] <> suffix,
               "starts_at_s" => epoch + left,
               "ends_at_s" => epoch + right
           }, index}
        end
      end)

    {rows,
     %{
       "rule" => "local_mean_solar_twilight",
       "even_site_centre_h" => 19,
       "odd_site_centre_h" => 5,
       "width_s" => width,
       "site_count" => length(sites),
       "centre_sun_at_or_below_minus_6_deg" => dark,
       "longitude_convention" => "east positive; LMST = UTC + longitude_deg/15"
     }}
  end

  defp wrapped(seconds), do: seconds - 86_400 * :math.floor(seconds / 86_400)
end
