defmodule Orbital.MissionAnalysis.Native.KernelV11 do
  @moduledoc false
  @nifs [
    solar_contacts: 4,
    shadow_grid: 6,
    states: 2,
    replay: 7,
    electrical_replay: 7,
    electrical_circuit: 7,
    battery_bus: 7,
    circuit: 7,
    thermal: 7,
    articulated: 7,
    wheel_hold: 6,
    stats: 2,
    diagnostic_epochs: 2,
    check: 7,
    diagnostics: 6,
    abi_version: 0
  ]
  def load(path), do: :erlang.load_nif(String.to_charlist(Path.expand(path)), 0)
  def abi_version, do: :erlang.nif_error(:nif_not_loaded)

  def shadow_grid(_, _, _, _, _, _), do: :erlang.nif_error(:nif_not_loaded)
  def solar_contacts(_, _, _, _), do: :erlang.nif_error(:nif_not_loaded)
  def states(_, _), do: :erlang.nif_error(:nif_not_loaded)
  def wheel_hold(_, _, _, _, _, _), do: :erlang.nif_error(:nif_not_loaded)
  def thermal(_, _, _, _, _, _, _), do: :erlang.nif_error(:nif_not_loaded)
  def circuit(_, _, _, _, _, _, _), do: :erlang.nif_error(:nif_not_loaded)
  def electrical_replay(_, _, _, _, _, _, _), do: :erlang.nif_error(:nif_not_loaded)
  def battery_bus(_, _, _, _, _, _, _), do: :erlang.nif_error(:nif_not_loaded)
  def electrical_circuit(_, _, _, _, _, _, _), do: :erlang.nif_error(:nif_not_loaded)
  def replay(_, _, _, _, _, _, _), do: :erlang.nif_error(:nif_not_loaded)
  def articulated(_, _, _, _, _, _, _), do: :erlang.nif_error(:nif_not_loaded)
  def stats(_, _), do: :erlang.nif_error(:nif_not_loaded)
  def diagnostic_epochs(_, _), do: :erlang.nif_error(:nif_not_loaded)

  def check(_anchors, _params, _start, _step, _count, _verdict, _skip),
    do: :erlang.nif_error(:nif_not_loaded)

  def diagnostics(_anchors, _params, _start, _step, _count, _verdict),
    do: :erlang.nif_error(:nif_not_loaded)
end

defmodule Orbital.MissionAnalysis.Native do
  @moduledoc """
  Optional trajectory, finite-Sun contact, battery and wheel replay and Earth-limb kernels. Build with `native/platform/build` and
  load the absolute library path without its platform extension on each worker.
  The input anchors are native-endian float64 rows of UTC seconds since J2000,
  inertial km and km/s. Each diagnostic row contains a limb status byte (0 supported,
  1 violated, 2 replay), an extra rule byte (0 absent, 1 proved, 2 unknown),
  three position components and two angular margins in degrees (zero placeholders
  outside the domain). Only scalar replay produces published evidence.
  """
  alias __MODULE__.KernelV11

  @doc "Sample packed UTC epochs, returning 152-byte big-endian inertial and terrestrial state rows."
  def states(trajectory, times),
    do: KernelV11.states(Orbital.Astro.Trajectory.handle(trajectory), times)

  def load!(path) do
    :ok = KernelV11.load(path)
    11 = KernelV11.abi_version()
    :ok
  end

  def available? do
    KernelV11.abi_version() == 11
  rescue
    ErlangError -> false
  end

  @doc false
  def parameters(body, {x, y, z}, low, high, model \\ :zonal) do
    radius = body.equatorial_radius_km
    {tag, mu, zonal} = Orbital.Astro.Trajectory.reconstruction(body, model)

    bytes =
      for value <- [mu, zonal, radius, x, y, z, low, high],
          into: <<>>,
          do: <<value::float-native>>

    <<bytes::binary, tag>>
  end

  @doc "Stop at the first flag, returning its index and code. Skip {offset, stride} or {0, 0}."
  defdelegate check(anchors, params, start, step, count, verdict, skip), to: KernelV11

  @doc "Return the first zero-based tick needing scalar review (count if none), and the packed rows."
  defdelegate diagnostics(anchors, params, start, step, count, verdict), to: KernelV11
end
