defmodule Orbital.Reflector.Path.Native.V1 do
  @moduledoc false
  @nifs [sample: 6, abi_version: 0]
  def load(path), do: :erlang.load_nif(String.to_charlist(Path.expand(path)), 0)
  def abi_version, do: :erlang.nif_error(:nif_not_loaded)

  def sample(_anchors, _params, _start, _step, _count, _optics),
    do: :erlang.nif_error(:nif_not_loaded)
end

defmodule Orbital.Reflector.Path.Native do
  @moduledoc """
  Optional fixed-attitude Earth path kernel. Build with `native/path/build` and
  load the absolute library path without its platform extension on each worker.
  The input anchors are native-endian float64 rows of UTC seconds since J2000,
  inertial km and km/s. Each result row contains a limb status byte (0 supported,
  1 violated, 2 replay), an optical mode byte (0 absent, 1 blocked, 2 unknown),
  three position components and two angular margins in degrees (zero placeholders
  outside the domain). Only scalar replay produces published evidence.
  """
  alias __MODULE__.V1
  alias Orbital.Astro.Propagators.Numerical.Gravity

  def load!(path) do
    :ok = V1.load(path)
    1 = V1.abi_version()
    :ok
  end

  def available? do
    V1.abi_version() == 1
  rescue
    ErlangError -> false
  end

  @doc false
  def parameters(body, {x, y, z}, low, high) do
    radius = body.equatorial_radius_km
    {mu, zonal} = Gravity.zonal_j2(body.mu_km3_s2, radius, body.j2)
    for value <- [mu, zonal, radius, x, y, z, low, high], into: <<>>, do: <<value::float-native>>
  end

  @doc "Return the first zero-based tick needing scalar review (count if none), and the packed rows."
  defdelegate sample(anchors, params, start, step, count, optics), to: V1
end
