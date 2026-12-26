defmodule Orbital.Evidence.ExternalTruth.GmatGravity do
  @moduledoc false
  @behaviour Orbital.Astro.ForceModels.Force
  alias Orbital.Astro.EarthOrientation.{Matrix, Parameters, Series}
  alias Orbital.Astro.FrameTransform.Tree
  alias Orbital.Astro.Propagators.Numerical.Gravity
  alias Orbital.Foundation.{Epoch, Frame}

  # This arc stays inside one UTC day without a leap second. GMAT linearly
  # interpolates pole and UT1 between midnight records and holds the first LOD.
  def interval(series, epoch) do
    midnight = Epoch.add(epoch, -43200)
    {:ok, a} = Series.parameters(series, midnight, :reject)
    {:ok, b} = Series.parameters(series, Epoch.add(midnight, 86400), :reject)
    {midnight, a.supplied, b.supplied}
  end

  def parameters({midnight, a, b}, epoch) do
    f = Epoch.diff(epoch, midnight) / 86400

    values =
      for k <- [:xp_arcsec, :yp_arcsec, :ut1_utc_s], into: %{}, do: {k, a[k] + f * (b[k] - a[k])}

    {:ok, p} = Parameters.new(Map.merge(values, %{lod_s: a.lod_s, dx_mas: 0, dy_mas: 0}))
    p
  end

  # Start at the tree root to precess MJ2000Eq numbers directly, without
  # inserting the EME2000 -> GCRS frame bias.
  def rotation(epoch, p, source \\ Frame.gcrf()) do
    {:ok, r} = Tree.prepare(source, Frame.itrf(), epoch, {:fk5, p, :none})
    r
  end

  @impl true
  def prepare(interval, ctx) do
    with {:ok, g} <- Gravity.prepare([degree: 2], ctx), do: {:ok, {g, interval}}
  end

  @impl true
  def describe({g, _}), do: Map.put(Gravity.describe(g), :body_frame, :fk5_nominal)

  @impl true
  def acceleration({g, interval}, t, r, v, stage) do
    epoch = Epoch.new!(t, :utc)
    matrix = rotation(epoch, parameters(interval, epoch)).matrix
    # Only the force evaluation changes axes. Integration remains inertial.
    case Gravity.acceleration(g, t, Matrix.rotate(matrix, r), v, stage) do
      {:error, _} = error -> error
      a -> Matrix.rotate(Matrix.transpose(matrix), a)
    end
  end
end
