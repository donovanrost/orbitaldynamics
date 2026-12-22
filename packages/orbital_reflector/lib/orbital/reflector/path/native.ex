defmodule Orbital.Reflector.Path.Native.V2 do
  @moduledoc false
  @nifs [check: 7, diagnostics: 6, abi_version: 0]
  def load(path), do: :erlang.load_nif(String.to_charlist(Path.expand(path)), 0)
  def abi_version, do: :erlang.nif_error(:nif_not_loaded)

  def check(_anchors, _params, _start, _step, _count, _optics, _skip),
    do: :erlang.nif_error(:nif_not_loaded)

  def diagnostics(_anchors, _params, _start, _step, _count, _optics),
    do: :erlang.nif_error(:nif_not_loaded)
end

defmodule Orbital.Reflector.Path.Native do
  @moduledoc """
  Optional fixed-attitude Earth path kernel. Build with `native/path/build` and
  load the absolute library path without its platform extension on each worker.
  The input anchors are native-endian float64 rows of UTC seconds since J2000,
  inertial km and km/s. Each diagnostic row contains a limb status byte (0 supported,
  1 violated, 2 replay), an optical mode byte (0 absent, 1 blocked, 2 unknown),
  three position components and two angular margins in degrees (zero placeholders
  outside the domain). Only scalar replay produces published evidence.
  """
  alias __MODULE__.V2
  alias Orbital.Astro.Propagators.Numerical.Gravity

  alias Orbital.Reflector.Path.Checks.ReflectedBeam

  def supports?({ReflectedBeam, %{scene: scene}, nil}, scene), do: true
  def supports?(_, _), do: false

  def hold_code(rules, mode) do
    case for({ReflectedBeam, _, _} <- rules, do: mode["parameters"]["optical_behavior"]) do
      [] -> 0
      ["blocked_by_assumption"] -> 1
      ["reflecting"] -> nil
      [_] -> 2
      _ -> nil
    end
  end

  def load!(path) do
    :ok = V2.load(path)
    2 = V2.abi_version()
    :ok
  end

  def available? do
    V2.abi_version() == 2
  rescue
    ErlangError -> false
  end

  @doc false
  def parameters(body, {x, y, z}, low, high) do
    radius = body.equatorial_radius_km
    {mu, zonal} = Gravity.zonal_j2(body.mu_km3_s2, radius, body.j2)
    for value <- [mu, zonal, radius, x, y, z, low, high], into: <<>>, do: <<value::float-native>>
  end

  @doc "Stop at the first flag, returning its index and code. Skip {offset, stride} or {0, 0}."
  defdelegate check(anchors, params, start, step, count, optics, skip), to: V2

  @doc "Return the first zero-based tick needing scalar review (count if none), and the packed rows."
  defdelegate diagnostics(anchors, params, start, step, count, optics), to: V2
end
