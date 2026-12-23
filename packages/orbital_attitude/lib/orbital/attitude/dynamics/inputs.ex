defmodule Orbital.Attitude.Dynamics.Inputs do
  @moduledoc false
  alias Orbital.Attitude.Profile
  alias Orbital.Foundation.{Arguments, Epoch, StateVector}
  @rad :math.pi() / 180

  def intervals(duration, step) do
    n = ceil(duration / step)
    if n > 1_000_000, do: raise(ArgumentError, "grid exceeds one million intervals")
    if n > 1 and (n - 1) * step >= duration, do: n - 1, else: n
  end

  def tape(%{srp: false, drag: false, gravity_gradient: false}, _, _, _), do: {:ok, <<>>}

  def tape(model, initial, s, source) when is_function(source, 1) do
    n = intervals(s.duration_s, s.tape_step_s)

    grid(s, n, s.tape_step_s, fn times, offsets ->
      with {:ok, rows} <- source.(times), true <- length(rows) == length(times) do
        {:ok,
         Enum.zip([times, offsets, rows])
         |> Enum.map(fn {t, dt, row} -> orbit_row(model, initial, t, dt, row) end)}
      else
        false -> {:error, :incomplete_orbit}
        error -> error
      end
    end)
  end

  def tape(_, _, _, _), do: {:error, :missing_orbit}

  defp orbit_row(m, i, t, dt, %{state: %StateVector{} = state} = row) do
    unless state.frame == i.frame and state.epoch.scale == i.epoch.scale and
             Epoch.to_seconds(state.epoch) == t,
           do: throw({:error, :orbit_frame_or_epoch})

    {x, y, z} = state.position_km
    {u, v, w} = state.velocity_km_s

    {a, b, c} =
      if m.srp, do: Arguments.vector!(row[:sun_position_km], "geocentric Sun"), else: {0, 0, 0}

    rho = if m.drag, do: :math.log(Arguments.positive!(row[:density_kg_m3], "density")), else: 0

    <<dt::float-native, x::float-native, y::float-native, z::float-native, u::float-native,
      v::float-native, w::float-native, a::float-native, b::float-native, c::float-native,
      rho::float-native>>
  end

  defp orbit_row(_, _, _, _, _), do: throw({:error, :invalid_orbit_row})

  def guidance(nil, _, _), do: {:ok, <<>>}

  def guidance(opts, i, s) do
    p = Keyword.fetch!(opts, :profile)

    unless p.frame == i.frame and p.time_scale == i.epoch.scale,
      do: raise(ArgumentError, "reference frame or scale mismatch")

    grid(s, s.ticks, s.tick_s, fn times, _ ->
      with {:ok, rows} <- Profile.reference_many(p, Keyword.get(opts, :sources, %{}), times) do
        {:ok,
         for row <- rows, into: <<>> do
           {a, b, c, d} = row.quaternion
           {x, y, z} = row.angular_velocity_deg_s
           {u, v, w} = row.angular_acceleration_deg_s2

           <<a::float-native, b::float-native, c::float-native, d::float-native,
             x * @rad::float-native, y * @rad::float-native, z * @rad::float-native,
             u * @rad::float-native, v * @rad::float-native, w * @rad::float-native>>
         end}
      end
    end)
  end

  defp grid(s, n, step, pack) do
    rows =
      for first <- 0..(n - 1)//2048 do
        last = min(n - 1, first + 2047)
        offsets = Enum.map(first..last, &(&1 * step))
        offsets = if last == n - 1, do: offsets ++ [s.duration_s], else: offsets
        times = Enum.map(offsets, &(s.epoch + &1))

        case pack.(times, offsets) do
          {:ok, bytes} -> bytes
          error -> throw(error)
        end
      end

    {:ok, IO.iodata_to_binary(rows)}
  catch
    {:error, _} = error -> error
    {:unknown, _} = error -> error
  end
end
