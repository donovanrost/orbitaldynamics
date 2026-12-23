defmodule Orbital.MissionReference.IlluminationSizing.Source do
  @moduledoc false
  alias Orbital.Astro.Constellation.ReferenceArc
  alias Orbital.Astro.EarthOrientation.{Matrix, Timeline}
  alias Orbital.Astro.{Constellation, Propagators.J2}
  alias Orbital.Foundation.{Arguments, CentralBody, Epoch, Frame, Vector3}
  alias Orbital.MissionReference.ReferenceMission
  alias Orbital.Reflector.Models.Illumination.Native.KernelV9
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

  def fleet(design, day, {calibrations, arcs}) do
    {e, calibrations} =
      Constellation.expand_cached!(design, sun(day, day.epoch), @year, calibrations)

    classes = e.evidence["classes"]
    alt = hd(classes)["altitude_km"]

    unless Enum.all?(classes, &(&1["altitude_km"] == alt)),
      do: raise(ArgumentError, "sizing requires a single altitude per design")

    {rows, arcs} =
      Enum.map_reduce(Tuple.to_list(e.orbits), arcs, fn {grid, data} = orbit, cache ->
        row =
          Map.get_lazy(cache, data, fn ->
            arc = Constellation.arc(orbit, 86400)
            {arc, errors(arc, grid, data)}
          end)

        {row, Map.put(cache, data, row)}
      end)

    {binaries, checks} = Enum.unzip(rows)
    errors = Enum.reduce(checks, fn a, b -> Map.merge(a, b, fn _, x, y -> max(x, y) end) end)
    members = Constellation.pack(e, e.slots, :indexed)
    evidence = Map.delete(e.evidence, "resolved_design")

    {%{
       altitude: alt,
       arcs: binaries,
       members: members,
       count: length(e.slots),
       errors: errors,
       evidence: evidence
     }, {calibrations, arcs}}
  end

  # Compare against separately initialized members, including fractional mesh phases.
  def errors(arc, grid, data) do
    seed = elem(grid, 0)

    for phase <- [0.0, 73.123, 287.65], t <- [7200, 43200, 86400], reduce: %{} do
      acc ->
        member = ReferenceArc.member(data, 42, phase)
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
    do: KernelV9.sizing_position(arc, member, t * 1.0) |> List.to_tuple()
end
