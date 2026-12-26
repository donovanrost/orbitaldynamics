defmodule Orbital.Evidence.ExternalTruth.GmatGravity do
  @moduledoc false
  @behaviour Orbital.Astro.ForceModels.Force
  alias Orbital.Astro.EarthOrientation.{Matrix, Parameters, Series}
  alias Orbital.Astro.FrameTransform.Tree
  alias Orbital.Astro.Propagators.Numerical.Gravity
  alias Orbital.Foundation.{Epoch, Frame}

  # This arc stays inside one UTC day without a leap second. GMAT linearly
  # interpolates pole and UT1 between midnight records and holds the first LOD.
  def interval(series, %Epoch{scale: :utc} = epoch, duration) do
    # Epoch seconds count from J2000 noon. Shift to a midnight day boundary.
    midnight = Epoch.new!(epoch.seconds - Integer.mod(epoch.seconds + 43200, 86400), :utc)
    tomorrow = Epoch.add(midnight, 86400)

    with :lt <- Epoch.compare(Epoch.add(epoch, duration), tomorrow),
         {:ok, t0} <- Epoch.convert(midnight, :tai),
         {:ok, t1} <- Epoch.convert(tomorrow, :tai),
         true <- Epoch.diff(t1, t0) == 86400,
         {:ok, a} <- Series.parameters(series, midnight, :reject),
         {:ok, b} <- Series.parameters(series, tomorrow, :reject) do
      {:ok, {midnight, a.supplied, b.supplied}}
    else
      {:error, _} = error -> error
      _ -> {:error, :unsupported_gmat_day}
    end
  end

  def parameters({midnight, a, b}, epoch) do
    f = Epoch.diff(epoch, midnight) / 86400

    if f >= 0 and f < 1 do
      values =
        for k <- [:xp_arcsec, :yp_arcsec, :ut1_utc_s],
            into: %{},
            do: {k, a[k] + f * (b[k] - a[k])}

      Parameters.new(Map.merge(values, %{lod_s: a.lod_s, dx_mas: 0, dy_mas: 0}))
    else
      {:error, :outside_gmat_day}
    end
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

    with {:ok, p} <- parameters(interval, epoch) do
      matrix = rotation(epoch, p).matrix
      # Only the force evaluation changes axes. Integration remains inertial.
      case Gravity.acceleration(g, t, Matrix.rotate(matrix, r), v, stage) do
        {:error, _} = error -> error
        a -> Matrix.rotate(Matrix.transpose(matrix), a)
      end
    end
  end
end
