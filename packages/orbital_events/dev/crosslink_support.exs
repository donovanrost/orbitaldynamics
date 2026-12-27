defmodule CrosslinkExample do
  alias Orbital.Astro.{
    EarthOrientation.Timeline,
    FrameTransform,
    Environment.AnalyticSun,
    Environment.AnalyticMoon
  }

  alias Orbital.Foundation.{Frame, Epoch}
  alias Orbital.Events.Crosslink, as: C
  @day 86400
  @n :math.sqrt(398_600.4418 / 7000 / 7000 / 7000)
  def sky(days, step \\ 600) do
    stop = days * @day
    {:ok, tl} = Timeline.prepare(:nominal, Epoch.new!(0, :tdb), Epoch.new!(stop, :tdb))

    rows =
      for t <- 0..stop//step do
        {:ok, r} =
          FrameTransform.prepare(
            Frame.earth_inertial_j2000(),
            Frame.itrf(),
            Epoch.new!(t, :tdb),
            tl
          )

        {elem(r.matrix, 2), AnalyticSun.position(%AnalyticSun{}, t), AnalyticMoon.position(t)}
      end

    C.environment(0, step, rows)
  end

  def orbit(inc, phase, node \\ 0) do
    {ci, si, cn, sn} = {:math.cos(inc), :math.sin(inc), :math.cos(node), :math.sin(node)}

    fn t ->
      x = 7000 * :math.cos(phase + @n * t)
      y = 7000 * :math.sin(phase + @n * t)

      {t, cn * x - sn * ci * y, sn * x + cn * ci * y, si * y, @n * (-cn * y - sn * ci * x),
       @n * (-sn * y + cn * ci * x), @n * si * x}
    end
  end

  def track(f, days \\ 1) do
    rows =
      for t <- 0..(days * @day)//10, into: <<>> do
        {_, x, y, z, u, v, w} = f.(t)

        <<t::float-native, x::float-native, y::float-native, z::float-native, u::float-native,
          v::float-native, w::float-native>>
      end

    C.track(rows)
  end

  def fleet do
    for i <- 0..9, j <- 0..9, into: %{} do
      {{i, j}, track(orbit(0.93, (j + i / 10) * :math.pi() / 5, i * :math.pi() / 5))}
    end
  end

  def neighbors do
    for i <- 0..9, j <- 0..9, d <- [{1, 0}, {0, 1}] do
      {{i, j}, {rem(i + elem(d, 0), 10), rem(j + elem(d, 1), 10)}}
    end
  end

  def model do
    term = [
      kind: :az_el,
      attitude: :rtn,
      mount: {1, 0, 0, 0},
      keyhole: 0.02,
      cone: 2.8,
      travel: {0, 3.1, -1.5, 1.5},
      rates: {0.02, 0.02},
      accelerations: {0.001, 0.001},
      paa: 0.00009,
      sun: 0.25,
      moon: 0.05,
      limb: 0.04
    ]

    C.new!(height: 80, minimum: 1, maximum: 6500, left: term, right: term)
  end
end
