defmodule Orbital.MissionReference.IlluminationSizing.Source do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation.{Matrix, Timeline}
  alias Orbital.Astro.{Constellation, Propagators.J2}
  alias Orbital.Foundation.{Arguments, CentralBody, Epoch, Frame, Vector3}
  alias Orbital.MissionReference.ReferenceMission
  alias Orbital.Reflector.Models.Illumination.Native.KernelV7
  @year 365.2422 * 86400

  def table,
    do:
      Application.app_dir(:orbital_mission_reference, "priv/sizing_sun.json")
      |> ReferenceMission.load!()

  def day(table, date) do
    %{"epoch_s" => start, "positions_km" => positions} = Map.fetch!(table["days"], date)

    {:ok, timeline} =
      Timeline.prepare(:nominal, Epoch.new!(start, :utc), Epoch.new!(start + 86400, :utc))

    values = List.to_tuple(Enum.map(positions, &List.to_tuple/1))
    %{epoch: start, timeline: timeline, values: values, step: table["step_s"]}
  end

  def sun(day, t) when t >= day.epoch and t <= day.epoch + 86400 do
    x = (t - day.epoch) / day.step
    i = min(floor(x), tuple_size(day.values) - 2)
    a = elem(day.values, i)
    b = elem(day.values, i + 1)
    Arguments.unit!(Vector3.add(a, Vector3.scale(Vector3.subtract(b, a), x - i)), "Sun")
  end

  def frame(day, t) do
    {:ok, r} =
      Timeline.rotation_at(day.timeline, Epoch.new!(t, :utc), Frame.earth_inertial_j2000())

    m = Matrix.multiply(r.from_tirs, r.to_tirs)
    {Matrix.rotate(m, sun(day, t)), m}
  end

  def pack(xs), do: for(x <- xs, into: <<>>, do: <<x::float>>)

  def frame_row(day, t) do
    {sun, {a, b, c}} = frame(day, t)
    pack([t - day.epoch | Enum.flat_map([sun, a, b, c], &Tuple.to_list/1)])
  end

  def fleet(shell, day) do
    {slots, orbits} = Constellation.ranked!(%{"shells" => [shell]}, sun(day, day.epoch), @year)
    {grid, data} = Map.fetch!(orbits, shell["id"])

    members =
      for {_, _, _, _, node, phase} <- slots, into: <<>> do
        {delay, angle} = Constellation.ShellOrbit.offset(data, node, phase)
        pack([delay, :math.cos(angle), :math.sin(angle)])
      end

    {members, grid, data}
  end

  def arc(seed, period) do
    body = CentralBody.earth()

    {rows, _} =
      Enum.map_reduce(0..(ceil((86400 + period) / 10) + 1), seed, fn _, state ->
        {:ok, next} = J2.coast(state, body, 10, 10)
        {pack(Tuple.to_list(state.position_km) ++ Tuple.to_list(state.velocity_km_s)), next}
      end)

    IO.iodata_to_binary(rows)
  end

  # Compare against separately initialized members, including fractional mesh phases.
  def errors(arc, grid, data) do
    seed = elem(grid, 0)

    for phase <- [0.0, 73.123, 287.65], t <- [7200, 43200, 86400], reduce: %{} do
      acc ->
        {delay, angle} = Constellation.ShellOrbit.offset(data, 42, phase)
        member = pack([delay, :math.cos(angle), :math.sin(angle)])
        initial = Constellation.ShellOrbit.member({grid, data}, 42, phase)

        state = %{
          seed
          | position_km: List.to_tuple(initial["position_km"]),
            velocity_km_s: List.to_tuple(initial["velocity_km_s"])
        }

        {:ok, truth} = J2.coast(state, CentralBody.earth(), t, 10)
        error = Vector3.norm(Vector3.subtract(position(arc, member, t), truth.position_km)) * 1000
        Map.update(acc, Integer.to_string(t), error, &max(&1, error))
    end
  end

  def position(arc, member, t),
    do: KernelV7.sizing_position(arc, member, t * 1.0) |> List.to_tuple()
end
