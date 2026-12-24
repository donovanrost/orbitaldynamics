defmodule Orbital.MissionAnalysis.Resource.Battery.Ageing do
  @moduledoc """
  Study-level degradation of balanced cells under a declared usage history.
  Calendar time is in days and absolute throughput in Ah per cell (both directions).
  Activation temperatures are activation energies divided by the gas constant.
  """
  alias Orbital.Foundation.Arguments, as: A
  alias Orbital.MissionAnalysis.Support

  @doc "Return remaining capacity and resistance multipliers relative to fresh cells."
  def factors(parameters, usage) do
    Support.fields!(
      parameters,
      ~w(reference_k calendar_days throughput_ah capacity resistance),
      "ageing"
    )

    Support.fields!(
      usage,
      ~w(calendar_days calendar_k mean_soc throughput_ah cycle_k depth),
      "usage"
    )

    ref = A.positive!(parameters["reference_k"], "reference temperature")
    calendar = exposure(parameters, usage, "calendar_days", "calendar_k", "mean_soc", ref)
    cycle = exposure(parameters, usage, "throughput_ah", "cycle_k", "depth", ref)

    [loss, growth] =
      for key <- ~w(capacity resistance) do
        p = parameters[key]
        Support.fields!(p, ~w(calendar cycle), key)
        damage(p["calendar"], calendar) + damage(p["cycle"], cycle)
      end

    if loss >= 1, do: raise(ArgumentError, "battery has no remaining capacity")
    {1.0 - loss, 1.0 + growth}
  end

  defp exposure(p, u, key, t, s, ref) do
    amount = A.number!(u[key], key, 0, 1.0e12) / A.positive!(p[key], key)
    {amount, 1 / ref - 1 / A.positive!(u[t], t), A.number!(u[s], s, 0, 1)}
  end

  defp damage(p, {amount, inverse, stress}) do
    Support.fields!(p, ~w(coefficient activation_k exponent stress_exponent), "fade law")

    A.number!(p["coefficient"], "coefficient", 0, 100) *
      :math.exp(A.number!(p["activation_k"], "activation", 0, 1.0e5) * inverse) *
      :math.pow(amount, A.positive!(p["exponent"], "exponent")) *
      :math.pow(stress, A.number!(p["stress_exponent"], "stress exponent", 0, 100))
  end
end
