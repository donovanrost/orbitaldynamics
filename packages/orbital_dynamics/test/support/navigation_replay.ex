defmodule NavigationReplay do
  @moduledoc false
  alias Orbital.Astro.{Scenario, Propagators.Numerical}
  alias Orbital.Estimation.{Filter, GNSS}
  alias Orbital.Foundation.{Epoch, Frame, Matrix, Spacecraft, StateVector}

  @minute 60_000_000_000
  @limit 5 * @minute
  @max 9_223_372_036_854_775_807
  @sd [0.005, 0.005, 0.005, 0.00005, 0.00005, 0.00005]
  @lower Matrix.pack(Matrix.diagonal(@sd))
  @noise GNSS.noise(0.005, 0.00005)

  def fixes(root) do
    for row <- File.stream!(Path.join(root, "fixes.txt")), into: %{} do
      [time | pv] = String.split(row)
      {String.to_integer(time), Enum.map(pv, &String.to_float/1)}
    end
  end

  def inputs(root) do
    records = fixes(root)

    for block <- String.split(File.read!(Path.join(root, "arcs.txt")), "\n\n", trim: true) do
      [name | rows] = String.split(block, "\n", trim: true)

      events =
        for row <- rows do
          [op, t | args] = String.split(row)
          event(op, String.to_integer(t), args, records)
        end

      %{name: name, events: events}
    end
  end

  defp event(op, t, [last], records) when op in ~w(prior singular nonfinite bad-pivot) do
    x =
      case op do
        "singular" -> List.duplicate(0.0, 6)
        "nonfinite" -> List.replace_at(Map.fetch!(records, t), 0, :nan)
        "prior" when t == @max - 1 -> Map.fetch!(records, Enum.min(Map.keys(records)))
        _ -> Map.fetch!(records, t)
      end

    l = if op == "bad-pivot", do: List.replace_at(@lower, 1, [0.0, 0.0]), else: @lower
    {:init, %{x: x, l: l, t: t, last: String.to_integer(last)}}
  end

  defp event("restart", t, [], _), do: {:restart, t}
  defp event("missing", t, [], _), do: {:tick, t, nil}

  defp event(op, t, args, records) do
    fix = %{t: t, x: Map.fetch!(records, t), r: @noise}

    f =
      case op do
        "fix" ->
          fix

        "nan" ->
          %{fix | t: String.to_integer(hd(args)), x: List.replace_at(fix.x, 0, :nan)}

        direction when direction in ["late", "future"] ->
          %{fix | t: String.to_integer(hd(args))}

        "indefinite" ->
          %{fix | r: put(@noise, 1, 1, -1.0)}

        "asymmetric" ->
          %{fix | r: put(@noise, 0, 1, 1.0e-6)}

        "correlated" ->
          %{
            fix
            | r:
                @noise
                |> put(0, 1, 5.0e-6)
                |> put(1, 0, 5.0e-6)
                |> put(1, 4, -5.0e-8)
                |> put(4, 1, -5.0e-8)
          }

        edit when edit in ~w(five hundred above below) ->
          %{fix | x: Enum.map(args, &String.to_float/1)}

        "overflow" ->
          :overflow

        "tiny" ->
          :tiny
      end

    {:tick, t, f}
  end

  defp put(a, i, j, x), do: List.update_at(a, i, &List.replace_at(&1, j, x))

  def run(job) do
    {rows, _} =
      Enum.map_reduce(job.events, nil, fn event, e ->
        {status, nis, next, residual} = step(event, e)
        {%{status: status, nis: nis, estimate: next, residual: residual}, next}
      end)

    %{name: job.name, rows: rows}
  end

  defp report(status, e), do: {status, nil, e, nil}
  defp step({:restart, t}, %{t: t} = e), do: step({:init, e}, e)

  defp step({:init, p}, old) do
    age = p.t - p.last

    if age in 0..@limit and rem(age, @minute) == 0 and Enum.all?(p.x, &is_float/1) and
         Enum.all?(p.l, &(List.last(&1) > 0)) do
      e =
        Map.merge(p, %{
          valid: true,
          outcome: "Initialized",
          nis: nil,
          accepted: 0,
          rejected: 0,
          missing: 0
        })

      report("Initialized", e)
    else
      report("InvalidInput", old)
    end
  end

  defp step(_, nil), do: report("NotInitialized", nil)
  defp step(_, %{valid: false} = e), do: report("RestartRequired", e)

  defp step({:tick, t, f}, e) do
    dt = t - e.t

    cond do
      dt < -@max - 1 or dt > @max ->
        report("InvalidInput", e)

      dt == 0 ->
        report("Duplicate", e)

      dt < 0 ->
        report("Late", e)

      dt != @minute ->
        report("OffGrid", e)

      # Numeric == detects zero radius across integer and float zeros. μ/r³ is undefined there.
      Enum.take(e.x, 3) == [0, 0, 0] ->
        report("NumericalError", %{e | valid: false, outcome: "NumericalError", nis: nil})

      true ->
        advance(e, t, f)
    end
  end

  defp screen(e, t, _) when t - e.last > @limit, do: "Expired"

  # The two extreme floating-point probes are Rust-only. For those rows
  # independently check the coast, with the specified failure as a control.
  defp screen(_, _, :overflow), do: "InnovationGate"
  defp screen(_, _, :tiny), do: "NumericalError"

  defp screen(_, t, f) do
    cond do
      is_nil(f) ->
        "Missing"

      :nan in f.x ->
        "InvalidInput"

      f.t < t ->
        "Late"

      f.t > t ->
        "OffGrid"

      f.r != Matrix.transpose(f.r) or not match?({:ok, _}, Matrix.cholesky(f.r, 6)) ->
        "NonSpdCovariance"

      true ->
        nil
    end
  end

  defp advance(e, t, f) do
    reason = screen(e, t, f)
    {node, record} = minute(e, t, if(is_nil(reason), do: f))

    status =
      case record do
        nil -> reason
        %{status: :edited} -> "InnovationGate"
        %{status: :accepted} -> "Accepted"
      end

    nis = if f == :overflow, do: :inf, else: record && record.mahalanobis_squared
    accepted = status == "Accepted"

    next = %{
      e
      | x: node.filtered,
        l: node.covariance_factor,
        t: t,
        last: if(accepted, do: t, else: e.last),
        outcome: status,
        nis: nis,
        valid: status not in ["Expired", "NumericalError"],
        accepted: e.accepted + if(accepted, do: 1, else: 0),
        rejected: e.rejected + if(not accepted and not is_nil(f), do: 1, else: 0),
        missing: e.missing + if(is_nil(f), do: 1, else: 0)
    }

    residual = if record, do: {record.raw, record.innovation_covariance}
    {status, nis, next, residual}
  end

  defp epoch(t) do
    0 = rem(t, 1_000_000_000)
    Epoch.new!(div(t, 1_000_000_000), :gps) |> Epoch.convert!(:tai)
  end

  defp split(x) do
    {r, v} = Enum.split(x, 3)
    {List.to_tuple(r), List.to_tuple(v)}
  end

  # Re-enter through the public filter at each minute so eligibility depends
  # solely on the preceding ground result. Jobs sent to peers are whole arcs.
  defp minute(e, t, f) do
    frame = Frame.earth_inertial_j2000()
    {r, v} = split(e.x)
    initial = StateVector.new!(r, v, epoch(e.t), frame)

    scenario =
      Scenario.new!(:navigation, Spacecraft.new!(:sat, 250), initial,
        duration_s: 60,
        output_step_s: 60
      )

    obs =
      if f do
        {r, v} = split(f.x)
        [GNSS.pv(epoch(t), frame, r, v, f.r)]
      else
        []
      end

    q = 1.0e-11

    {:ok, result} =
      Filter.run(scenario, [{Numerical.Gravity, degree: 2}], obs,
        covariance: Matrix.covariance(Matrix.expand(e.l)),
        relinearize: :every_update,
        integrator: {Numerical.RK4, max_step_s: 30},
        noise_step_s: 60,
        process_noise: {:snc, [frame: :inertial, psd: {q, q, q}]},
        output_epochs: [epoch(t)]
      )

    [_, node] = result.nodes
    true = node.epoch == epoch(t)
    true = length(result.residuals) == length(obs)
    {node, List.first(result.residuals)}
  end
end
