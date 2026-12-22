defmodule Orbital.MissionReference.ReferenceResolution.Platform do
  @moduledoc "Optional platform kernels sharing a native timeline with the reflector search."
  alias Orbital.Reflector.Models.Illumination.{Native, Search}
  defdelegate available(), to: Native
  defdelegate path_available?(), to: Orbital.Reflector.Path.Native, as: :available?
  defdelegate prepare(scene, rows, step), to: Search
  defdelegate contacts(source, grid, radii, controls), to: Native.KernelV5, as: :contacts_v1

  defdelegate parameters(body, axis, low, high), to: Orbital.Reflector.Path.Native

  defdelegate check(anchors, params, start, step, count, optics, skip),
    to: Orbital.Reflector.Path.Native

  defdelegate supports?(rule, scene), to: Orbital.Reflector.Path.Native
  defdelegate hold_code(rules, mode), to: Orbital.Reflector.Path.Native
end
