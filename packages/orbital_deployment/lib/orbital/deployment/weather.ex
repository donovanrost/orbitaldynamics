defmodule Orbital.Deployment.Weather do
  @moduledoc false
  alias Orbital.Astro.{
    Environment.NRLMSISE00,
    Environment.Atmosphere,
    ForceModels.AtmosphericDrag,
    ReferenceData.MsisWeather
  }

  alias Orbital.Foundation.{CentralBody, Epoch, Spacecraft}
  alias Orbital.Deployment.Orbit
  @omega 7.292115e-5
  @day 86400
  @step 20
  def indices("low"), do: indices([65, 65, 0])
  def indices("moderate"), do: indices([140, 140, 15])
  def indices("high"), do: indices([250, 250, 45])

  def indices([f, avg, ap]) do
    case MsisWeather.constant(f, avg, ap) do
      {:ok, w} -> w
      _ -> raise ArgumentError, "invalid weather indices"
    end
  end

  def indices(_), do: raise(ArgumentError, "unknown weather band")

  def options(c, band) do
    provider =
      {NRLMSISE00,
       [
         weather: indices(band),
         backend: c.backend,
         body_frame: {:uniform_rotation, c.epoch, 0, @omega}
       ]}

    [atmosphere_provider: provider]
  end

  def table(%{drag: false}), do: nil

  def table(c) do
    state = hd(c.craft).state

    context = %{
      central_body: CentralBody.earth(),
      initial_state: state,
      spacecraft: Spacecraft.new!(:sample, 1.0, area_m2: 1.0, drag_coefficient: 1.0)
    }

    {:ok, p} = AtmosphericDrag.prepare(options(c, c.forecast), context)
    hi = Enum.max([c.m.a | c.grid] ++ Enum.map(c.craft, & &1.a))
    lo = c.floor
    count = max(1, ceil((hi - lo) / @step))

    rows =
      for day <- 0..ceil(List.last(c.times) / @day) do
        t = day * @day
        w = hd(c.craft).w + c.m.w * t
        {:ok, stage} = Atmosphere.stage(p.atmosphere, Epoch.to_seconds(c.epoch) + t, nil)

        for k <- 0..count do
          a = lo + k * @step

          values =
            for j <- 0..15 do
              r = Orbit.position(a, c.m.i, w, j * 22.5)

              p.atmosphere.driver.density(stage, r)
            end

          :math.log(Enum.sum(values) / 16)
        end
        |> List.to_tuple()
      end

    %{rows: List.to_tuple(rows), lo: lo, cos_i: :math.cos(c.m.i * :math.pi() / 180)}
  end

  # Multiply by Cd A / mass to get positive decay in km/s. The 1000
  # converts the mixed SI density/area and kilometre orbital units.
  def loss(nil, _, _), do: 0.0

  def loss(table, a, t) do
    d = min(floor(t / @day), tuple_size(table.rows) - 2)
    x = t / @day - d
    l = interp(elem(table.rows, d), (a - table.lo) / @step)
    h = interp(elem(table.rows, d + 1), (a - table.lo) / @step)
    rho = :math.exp(l + x * (h - l))
    f = 1 - @omega * a * table.cos_i / :math.sqrt(Orbit.mu() / a)
    f * f * 1000 * rho * :math.sqrt(Orbit.mu() * a)
  end

  defp interp(row, x) do
    k = max(0, min(floor(x), tuple_size(row) - 2))
    elem(row, k) + (x - k) * (elem(row, k + 1) - elem(row, k))
  end
end
