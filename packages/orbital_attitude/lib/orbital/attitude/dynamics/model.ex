defmodule Orbital.Attitude.Dynamics.Model do
  @moduledoc """
  Constant locked inertia, wheel axes and limits, and one-sided body plates.
  All quantities use SI. The optional torque curve is a list of
  {absolute speed in rad/s, available motoring torque in Nm} points.
  """
  alias Orbital.Foundation.{Arguments, CentralBody, Vector3}
  alias Orbital.Attitude.Motion.{Inertia, Allocation}
  @zero {0.0, 0.0, 0.0}
  @enforce_keys [
    :j,
    :inverse,
    :plates,
    :wheels,
    :bias_nm,
    :drag,
    :gravity_gradient,
    :srp,
    :mu_km3_s2,
    :radius_km
  ]
  defstruct @enforce_keys

  def new!(opts) do
    opts =
      Keyword.validate!(opts, [
        :inertia_tensor_kg_m2,
        wheels: [],
        plates: [],
        bias_nm: @zero,
        gravity_gradient: false,
        drag: false,
        srp: false
      ])

    j = Inertia.new!(Keyword.fetch!(opts, :inertia_tensor_kg_m2))
    plates = Enum.map(opts[:plates], &plate/1)

    unless Enum.all?([opts[:gravity_gradient], opts[:drag], opts[:srp]], &is_boolean/1),
      do: raise(ArgumentError, "expected boolean torque switches")

    if (opts[:drag] or opts[:srp]) and plates == [],
      do: raise(ArgumentError, "plate forces need surfaces")

    earth = CentralBody.earth()

    %__MODULE__{
      j: j,
      inverse: Inertia.inverse(j),
      plates: plates,
      wheels: wheels(opts[:wheels]),
      bias_nm: Arguments.vector!(opts[:bias_nm], "bias torque"),
      gravity_gradient: opts[:gravity_gradient],
      drag: opts[:drag],
      srp: opts[:srp],
      mu_km3_s2: earth.mu_km3_s2,
      radius_km: earth.equatorial_radius_km
    }
  end

  @doc """
  Prepare constant-torque slew timing from a supplied rotor state in N m s.
  Use the propagated state's attitude and inertial rate as the transition source.
  Only constant body bias is supported. Environmental and speed-dependent
  torques require a separate planning model.
  """
  def agility!(%__MODULE__{} = m, h) do
    if length(m.wheels) < 3 or m.drag or m.srp or m.gravity_gradient or
         Enum.any?(m.wheels, &(&1.curve != [])),
       do:
         raise(
           ArgumentError,
           "slew timing requires at least three flat-rated wheels and constant bias only"
         )

    axes = Enum.map(m.wheels, & &1.axis)
    capacity = List.to_tuple(Enum.map(m.wheels, & &1.cap))

    Orbital.Attitude.Motion.Agility.new(%{
      axes: axes,
      inertia: m.j,
      capacity: capacity,
      motor: List.to_tuple(Enum.map(m.wheels, & &1.rated)),
      allocator: Allocation.prepare(axes, capacity, "pseudoinverse"),
      initial: List.to_tuple(momenta!(m, h)),
      disturbance: m.bias_nm,
      unload_modes: %{},
      momentum_headroom_fraction: 0.0,
      torque_headroom_fraction: 0.0
    })
  end

  @doc false
  def momenta!(m, h) do
    if length(h) != length(m.wheels), do: raise(ArgumentError, "one momentum per wheel required")

    Enum.zip_with(h, m.wheels, fn x, wheel ->
      Arguments.number!(x, "wheel momentum", -wheel.cap, wheel.cap)
    end)
  end

  defp plate(p) do
    Arguments.fields!(p, [:area_m2, :normal_b, :cop_b_m, :cd, :rho_spec, :rho_diff], "plate")
    n = Arguments.vector!(p.normal_b, "plate normal")
    if abs(Vector3.norm(n) - 1) > 1.0e-10, do: raise(ArgumentError, "unit plate normal required")
    spec = Arguments.number!(p.rho_spec, "specular fraction", 0, 1)
    diff = Arguments.number!(p.rho_diff, "diffuse fraction", 0, 1)
    if spec + diff > 1, do: raise(ArgumentError, "negative absorptivity")

    %{
      p
      | normal_b: n,
        cop_b_m: Arguments.vector!(p.cop_b_m, "centre of pressure"),
        area_m2: Arguments.positive!(p.area_m2, "area"),
        cd: Arguments.number!(p.cd, "drag coefficient", 0, 1.0e15),
        rho_spec: spec,
        rho_diff: diff
    }
  end

  defp wheels([]), do: []

  defp wheels(specs) when length(specs) <= 64 do
    wheels = Enum.map(specs, &wheel/1)

    if length(wheels) < 3 do
      wheels
    else
      {_, rows} = Allocation.prepare(Enum.map(wheels, & &1.axis), nil, "pseudoinverse")
      Enum.zip_with(wheels, rows, fn w, row -> %{w | allocation: row} end)
    end
  end

  defp wheels(_), do: raise(ArgumentError, "at most 64 wheels supported")

  defp wheel(opts) do
    opts =
      Keyword.validate!(opts, [
        :axis,
        :max_torque_nm,
        :capacity_nms,
        :rotor_kg_m2,
        :max_speed_rad_s,
        torque_speed: []
      ])

    cap = Arguments.positive!(opts[:capacity_nms], "wheel capacity")

    rotor =
      case {opts[:rotor_kg_m2], opts[:max_speed_rad_s]} do
        {nil, nil} -> 0.0
        {nil, s} -> cap / Arguments.positive!(s, "max speed")
        {j, nil} -> Arguments.positive!(j, "rotor inertia")
        _ -> raise ArgumentError, "choose rotor inertia or max speed"
      end

    curve =
      Enum.map(opts[:torque_speed], fn {x, y} ->
        {Arguments.number!(x, "wheel speed", 0, 1.0e15),
         Arguments.number!(y, "wheel torque", 0, 1.0e15)}
      end)

    unless curve == [] or
             (rotor > 0 and elem(hd(curve), 0) == 0 and
                elem(List.last(curve), 0) * rotor >= cap * (1 - 1.0e-14) and
                Enum.all?(Enum.chunk_every(curve, 2, 1, :discard), fn [{x, a}, {y, b}] ->
                  x < y and a >= b
                end)),
           do:
             raise(ArgumentError, "expected nonincreasing torque over the full wheel speed range")

    %{
      axis: Arguments.unit!(opts[:axis], "wheel axis"),
      rated: Arguments.positive!(opts[:max_torque_nm], "wheel rating"),
      cap: cap,
      rotor: rotor,
      curve: curve,
      allocation: @zero
    }
  end
end
