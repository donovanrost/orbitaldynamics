# Evaluator only. Use the original padded PV and the same force preparation.
defmodule ForceTerms do
  alias Orbital.Astro.{Environment.BodyFrame, ForceModels.GravityField}
  alias Orbital.Foundation.{Epoch, Vector3}

  defp bytes(x) when is_tuple(x), do: bytes(Tuple.to_list(x))
  defp bytes(x) when is_list(x), do: Enum.map(x, &bytes/1)
  defp bytes(x), do: <<x::little-float>>

  def generate(dir, path) do
    s = EstimationBench.scenario(1808, 1)
    [{GravityField, opts}, drag, {third, [sun, moon]} = both, srp] = EstimationBench.full(s, path)
    {:ok, c} = GravityField.Coefficients.load(path, degree: 20)
    d = c.description
    pairs = for n <- 0..20, m <- 0..n, do: Map.fetch!(c.terms, {n, m})
    File.write!(Path.join(dir, "coefficients"), bytes([d.mu_km3_s2, d.radius_km, pairs]))

    fields =
      for {n, m} <-
            [{2, 0}, {3, 0}, {4, 0}, {6, 0}, {20, 0}] ++
              Enum.map([2, 3, 4, 6, 8, 12, 16, 20], &{&1, &1}) do
        {:ok, table} = GravityField.Coefficients.load(path, degree: n, order: m)
        {:ok, prepared} = GravityField.prepare_field(table, backend: :native)
        prepared
      end

    for i <- 0..3 do
      epoch = Epoch.add(s.initial_state.epoch, i * 7200)
      ctx = %{s | initial_state: %{s.initial_state | epoch: epoch}}
      {:ok, g} = GravityField.prepare(opts, ctx)

      {:ok, {axes, _, _, _}} = BodyFrame.at(g.orientation, Epoch.to_seconds(epoch) + 4, nil)
      File.write!(Path.join(dir, "axes#{i}"), bytes(axes))

      env =
        for {mod, config} <- [{third, [sun]}, {third, [moon]}, drag, srp, both] do
          {:ok, p} = mod.prepare(config, ctx)
          fn t, r, v -> mod.acceleration(p, t, r, v, nil) end
        end

      pv = File.read!(Path.join(dir, "full#{i}"))

      rows =
        for <<x::little-float, y::little-float, z::little-float, u::little-float, w::little-float,
              h::little-float <- pv>>, do: {{x, y, z}, {u, w, h}}

      1809 = length(rows)

      data =
        for {{r, v}, k} <- Enum.with_index(rows) do
          t = Epoch.to_seconds(epoch) + k
          {:ok, {m, _, _, _}} = BodyFrame.at(g.orientation, t, nil)
          [sun, moon, drag, srp, both] = Enum.map(env, & &1.(t, r, v))

          total =
            Enum.reduce(
              [drag, both, srp],
              GravityField.acceleration(g, t, r, v, nil),
              &Vector3.add/2
            )

          {_, hessian, nil, []} = GravityField.partials(g, t, r, v, nil, [])

          a =
            for f <- fields, do: GravityField.acceleration(%{g | kernel: f.kernel}, t, r, v, nil)

          bytes([m, hessian, total, sun, moon, drag, srp, a])
        end

      File.write!(Path.join(dir, "terms#{i}"), data)
    end
  end
end
