defmodule Orbital.Events.Crosslink.Model do
  @moduledoc "Checked crosslink declarations. Distances in km, time in seconds and angles in radians."
  alias Orbital.Foundation.{Arguments, Quaternion}
  @pi :math.pi()
  @doc "Declare the reference ellipsoid, optional margins and endpoint terminals."
  def new!(opts) do
    opts =
      Keyword.validate!(opts, [
        :left,
        :right,
        :minimum,
        :maximum,
        height: 0,
        a: 6378.137,
        b: 6356.752314245,
        mu: 398_600.4418,
        bright: 0
      ])

    a = Arguments.positive!(opts[:a], "equatorial radius")
    b = Arguments.number!(opts[:b], "polar radius", 0.9 * a, a)

    if opts[:minimum] && opts[:maximum] && opts[:minimum] > opts[:maximum],
      do: raise(ArgumentError, "reversed range limits")

    model = %{
      a: a,
      b: b,
      mu: nonnegative(opts[:mu]),
      height: optional(opts[:height]),
      bright: nonnegative(opts[:bright]),
      minimum: optional(opts[:minimum]),
      maximum: optional(opts[:maximum]),
      left: terminal(opts[:left]),
      right: terminal(opts[:right])
    }

    if is_nil(model.height) and is_nil(model.minimum) and is_nil(model.maximum) and
         is_nil(model.left) and is_nil(model.right),
       do: raise(ArgumentError, "at least one constraint required")

    model
  end

  defp terminal(nil), do: nil

  defp terminal(opts) do
    opts =
      Keyword.validate!(opts, [
        :kind,
        :mount,
        :attitude,
        :cone,
        :field,
        :travel,
        :keyhole,
        :rates,
        :accelerations,
        :sun,
        :moon,
        :limb,
        :paa
      ])

    case Keyword.fetch!(opts, :kind) do
      :fixed ->
        if is_nil(opts[:cone]) or
             Enum.any?(~w(field travel keyhole rates accelerations)a, &opts[&1]),
           do: raise(ArgumentError, "fixed terminal requires a cone and no gimbal")

      :az_el ->
        unless is_number(opts[:keyhole]) and opts[:keyhole] > 0 and opts[:keyhole] < @pi / 2,
          do: raise(ArgumentError, "positive gimbal keyhole below pi/2 required")

      _ ->
        raise ArgumentError, "invalid terminal kind"
    end

    if opts[:field] && opts[:cone], do: raise(ArgumentError, "choose one field of regard")

    {mode, q} =
      case Keyword.fetch!(opts, :attitude) do
        {:inertial, q} ->
          {0, Quaternion.new!(q)}

        kind when kind in [:rtn, :lvlh, :sampled] ->
          {Map.fetch!(%{rtn: 1, lvlh: 2, sampled: 3}, kind), {1.0, 0.0, 0.0, 0.0}}

        _ ->
          raise ArgumentError, "invalid attitude"
      end

    %{
      attitude: mode,
      body: q,
      mount: Quaternion.new!(Keyword.fetch!(opts, :mount)),
      cone: angle(opts[:cone]),
      field: box(opts[:field]),
      travel: box(opts[:travel]),
      keyhole: angle(opts[:keyhole]),
      rates: pair(opts[:rates]),
      accelerations: pair(opts[:accelerations]),
      sun: angle(opts[:sun]),
      moon: angle(opts[:moon]),
      limb: angle(opts[:limb]),
      paa: angle(opts[:paa])
    }
  end

  defp box(nil), do: nil

  defp box({center, half, lo, hi}) do
    {Arguments.number!(center, "azimuth", -@pi, @pi),
     Arguments.number!(half, "half width", 0, @pi),
     Arguments.number!(lo, "lower elevation", -@pi / 2, @pi / 2),
     Arguments.number!(hi, "upper elevation", lo, @pi / 2)}
  end

  defp angle(nil), do: nil
  defp angle(x), do: Arguments.number!(x, "angle", 0, @pi)
  defp pair(nil), do: nil
  defp pair({a, b}), do: {nonnegative(a), nonnegative(b)}
  defp optional(nil), do: nil
  defp optional(x), do: nonnegative(x)
  defp nonnegative(x), do: Arguments.number!(x, "crosslink limit", 0, 1.0e15)
end
