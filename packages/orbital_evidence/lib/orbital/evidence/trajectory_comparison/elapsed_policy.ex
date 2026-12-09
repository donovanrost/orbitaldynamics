defmodule Orbital.Evidence.TrajectoryComparison.ElapsedPolicy do
  @moduledoc "Sample-wise linear acceptance bounds for trajectories with an explicit elapsed-time origin."
  @units %{
    "position_norm" => "m",
    "velocity_norm" => "m/s",
    "position_component" => "m",
    "velocity_component" => "m/s",
    "range" => "m",
    "elevation" => "deg"
  }

  def validate(%{"origin_s" => t, "rationale" => r, "limits" => limits})
      when is_number(t) and is_binary(r) and r != "" and is_map(limits) and map_size(limits) > 0 do
    if Enum.all?(limits, fn
         {k, %{"unit" => u, "floor" => f, "rate" => v, "rate_unit" => ru} = limit}
         when is_number(f) and f >= 0 and is_number(v) and v >= 0 and is_binary(u) ->
           not Map.has_key?(limit, "bound") and @units[k] == u and ru == u <> "/s"

         _ ->
           false
       end), do: :ok, else: {:error, :invalid_policy}
  end

  def validate(_), do: {:error, :invalid_policy}

  def validate_origin(%{"origin_s" => origin, "kind" => "linear_in_elapsed_time"}, [{t, _, _} | _])
      when t < origin, do: {:error, :before_policy_origin}

  def validate_origin(_, _), do: :ok

  def bound(limit, t, origin), do: limit["floor"] + limit["rate"] * (t - origin)

  def sample(policy, key, t, residual) do
    if limit = policy["limits"][key] do
      b = bound(limit, t, policy["origin_s"])
      {ratio(residual, b), t, residual, b}
    end
  end

  # nil represents an unbounded ratio when a nonzero error breaches a zero bound.
  def ratio(n, b) when b > 0, do: n / b
  def ratio(n, _) when n == 0, do: 0.0
  def ratio(_, _), do: nil

  def worse(nil, sample), do: sample
  def worse({nil, _, _, _} = unbounded, _), do: unbounded
  def worse(_, {nil, _, _, _} = unbounded), do: unbounded
  def worse({a, _, _, _} = first, {b, _, _, _} = second), do: if(b > a, do: second, else: first)

  def summary(raw, nil, nil), do: put_limiting(raw, nil, nil, nil, nil)

  def summary(raw, nil, bound),
    do: put_limiting(raw, raw["margin"], raw["worst_epoch_s"], raw["max"], bound)

  def summary(raw, {ratio, t, n, b}, _),
    do: put_limiting(%{raw | "status" => if(n <= b, do: "pass", else: "fail")}, ratio, t, n, b)

  defp put_limiting(raw, ratio, t, n, b) do
    raw
    |> Map.delete("margin")
    |> Map.merge(%{
      "max_ratio" => ratio,
      "limiting_epoch_s" => t,
      "limiting_residual" => n,
      "limiting_bound" => b
    })
  end
end
