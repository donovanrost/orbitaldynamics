defmodule Orbital.Astro.FrameTransform.Kinematic do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation.{CIPTable, Native, Parameters, Timeline}
  alias Orbital.Astro.FrameTransform.Prepared
  alias Orbital.Foundation.{Epoch, Frame}
  @itrf Frame.itrf()
  @gcrf Frame.gcrf()
  @eme Frame.earth_inertial_j2000()

  def route(src, dst, scale, reject, order) when order in [:prepared, :tree] do
    inverse = src == @itrf
    celestial = if inverse, do: dst, else: src

    if (inverse or dst == @itrf) and celestial in [@gcrf, @eme] and
         scale in [:utc, :tai, :tt, :tdb] do
      {Native.scale(scale), celestial == @eme, inverse, reject, order == :tree}
    end
  end

  def motion(%Timeline{source: :nominal}), do: {0.0, {0.0, 0.0, 0.0, 0.0}, nil}
  def motion(%Timeline{source: %Parameters{} = p}), do: motion(p)

  def motion(%Parameters{ut1_tai: offset} = p) do
    dat =
      case offset do
        nil -> nil
        {n, d} when is_integer(n) and d == p.supplied.ut1_utc_s -> -n
        _ -> :unsupported
      end

    if dat != :unsupported and is_number(p.ut1_rate) do
      {x, y, dx, dy} = p.pole_rates
      {p.ut1_rate * 1.0, {x * 1.0, y * 1.0, dx * 1.0, dy * 1.0}, dat}
    else
      :unsupported
    end
  end

  def motion(_), do: nil

  def prepare(src, dst, e, %Timeline{cip: %CIPTable{}, packed: data} = tl) when is_tuple(data) do
    with route when not is_nil(route) <-
           route(src, dst, e.scale, tl.predicted == :reject, :prepared),
         {:ok, tr, nil} <- query(data, route, motion(tl), e, nil) do
      {:ok, tr}
    end
  end

  def prepare(_, _, _, _), do: nil

  def station(dst, e, p, %Timeline{cip: %CIPTable{} = cip, packed: data}) when is_tuple(data) do
    with route when not is_nil(route) <- route(@itrf, dst, e.scale, false, :tree),
         {:ok, tr, nil} <- query(Timeline.sample_data(p, cip, e, data), route, motion(p), e, nil) do
      {:ok, tr}
    end
  end

  def station(_, _, _, _), do: nil

  # A sampled IERS edge already has publication and prediction evidence.
  # Use the sampled values and rates, without consulting the daily series again.
  def transform(state, dst, {:iers, %Parameters{} = p, %CIPTable{} = cip}, packed) do
    e = state.epoch

    with route when not is_nil(route) <- route(state.frame, dst, e.scale, false, :tree),
         data when is_tuple(data) <- Timeline.sample_data(p, cip, e, packed) do
      query(data, route, motion(p), e, {floats(state.position_km), floats(state.velocity_km_s)})
    end
  end

  def transform(_, _, _, _), do: nil
  defp floats({x, y, z}), do: {x * 1.0, y * 1.0, z * 1.0}

  defp query(_, _, :unsupported, _, _), do: nil

  defp query(data, route, motion, e, state) do
    with {m, w, {ts, tf}, {us, uf}, out} <-
           Native.prepare_state(data, route, motion, {e.seconds, e.femtoseconds}, state) do
      {:ok,
       %Prepared{matrix: m, omega: w, tt: Epoch.new!(ts, tf, :tt), ut1: Epoch.new!(us, uf, :ut1)},
       out}
    end
  rescue
    ArgumentError -> nil
  end
end
