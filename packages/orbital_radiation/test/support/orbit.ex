defmodule Orbital.Radiation.Orbit do
  @moduledoc false
  alias Orbital.Foundation.{Frame, Epoch, StateVector}
  alias Orbital.Events.EventSearch.Source
  @mu 398_600.4418
  @omega 7.292115e-5
  @perigee 6878.137
  @incl 28.5 * :math.pi() / 180
  def source(kind, days \\ 1, frame \\ Frame.itrf()) do
    a = if kind == :leo, do: @perigee, else: (@perigee + 42164) / 2
    n = :math.sqrt(@mu / (a * a * a))
    e = 1 - @perigee / a
    stop = if kind == :leo, do: days * 86400, else: 2 * :math.pi() / n

    sample = fn t ->
      mean = n * t

      u =
        if e == 0,
          do: mean,
          else:
            Enum.reduce(1..8, mean, fn _, x ->
              x - (x - e * :math.sin(x) - mean) / (1 - e * :math.cos(x))
            end)

      du = n / (1 - e * :math.cos(u))
      b = a * :math.sqrt(1 - e * e)
      angle = if frame == Frame.itrf(), do: -@omega * t, else: 0
      {x, y, z} = rotate(a * (:math.cos(u) - e), b * :math.sin(u), angle)
      {vx, vy, vz} = rotate(-a * du * :math.sin(u), b * du * :math.cos(u), angle)

      vel =
        if frame == Frame.itrf(), do: {vx + @omega * y, vy - @omega * x, vz}, else: {vx, vy, vz}

      {:ok, StateVector.new!({x, y, z}, vel, Epoch.new!(t, :tai), frame)}
    end

    Source.new!(sample, Epoch.new!(0, :tai), Epoch.new!(stop, :tai), frame, %{
      "evaluation" => "two_body_uniform_rotation"
    })
  end

  def starting_at(source, offset) do
    %{
      source
      | start: Epoch.add(source.start, offset),
        stop: Epoch.add(source.stop, offset),
        sampler: fn t ->
          {:ok, state} = source.sampler.(t - offset)
          {:ok, %{state | epoch: Epoch.new!(t, source.start.scale)}}
        end
    }
  end

  defp rotate(x, y, a),
    do:
      {x * :math.cos(a) - y * :math.cos(@incl) * :math.sin(a),
       x * :math.sin(a) + y * :math.cos(@incl) * :math.cos(a), y * :math.sin(@incl)}

  def model(name) do
    root = System.fetch_env!("RADIATION_DATA")
    field = if name == :ap8max, do: "gsfc66.dat", else: "jensen_cain_62.dat"

    Orbital.Radiation.TrappedFlux.prepare!(
      name,
      File.read!(Path.join(root, "#{name}.asc")),
      File.read!(Path.join(root, field))
    )
  end

  def controls(s, step \\ 10),
    do: [
      starts_at: s.start,
      ends_at: s.stop,
      max_check_step_s: step,
      time_tolerance_s: 0.05,
      max_evaluations: 100_000,
      max_iterations: 48
    ]
end
