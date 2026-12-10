defmodule Orbital.Reflector.Models.Illumination.Native do
  @moduledoc """
  Optional CPU kernel for bounded illumination scans. Load the compiled cdylib
  using its absolute path without the platform extension before starting workers.
  The Elixir wrapper checks frame, epoch, radius and environment coverage before
  handing the kernel big-endian f64 positions, Sun directions in terrestrial coordinates.
  """
  alias __MODULE__.KernelV4

  def load!(path, options \\ []) do
    points = Keyword.get(options, :point_backend, :native)
    unless points in [:native, :elixir], do: raise(ArgumentError, "invalid point backend")

    :ok = KernelV4.load(path)
    4 = KernelV4.abi_version()

    if Keyword.get(options, :combine_workers, false),
      do: Orbital.Reflector.Models.Illumination.Batch.start()

    :persistent_term.put(
      {__MODULE__, :point_backend},
      if(points == :elixir, do: :elixir, else: {:native, 4})
    )

    :persistent_term.put({__MODULE__, :loaded}, true)
  end

  def point_backend, do: :persistent_term.get({__MODULE__, :point_backend}, :elixir)
  def available, do: :persistent_term.get({__MODULE__, :loaded}, false)
  defdelegate abi_version(), to: KernelV4

  @doc """
  Classifies one fixed J2 anchor interval against packed zero-altitude sites.
  Used by the shadow benchmark. All inputs are big-endian float64 values.

  The block contains inertial position, velocity, endpoint position, midpoint
  unit Sun vector, midpoint Earth angle, duration, Earth and Sun angular speed
  bounds, exterior acceleration bound, body radius, tracking lookback, and a
  position error bound for the preceding lookback (negative when unavailable).
  Units are km, s and radians. Each site contains its Earth-fixed unit normal,
  beam diameter in metres per km of range, minimum sine of elevation, maximum
  sine of solar elevation, minimum incidence cosine, mirror dimension and
  target diameter in metres, minimum irradiance, maximum reflected power,
  maximum tracking rate in degrees per second, and the ITRF site origin in km.

  Each site returns a byte count followed by three-byte runs. A run contains
  its exclusive ending tick (sixteenths of this anchor), classification and
  limiting constraint. Code 0 excludes the run, 2 needs fine evaluation, and
  3 certifies its interior. Code 1 certifies only the portion at or after the
  anchor start plus lookback. The final run includes the stored right endpoint.
  """
  defdelegate classify_interval(block, sites), to: KernelV4
end
