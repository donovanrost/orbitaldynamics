defmodule Orbital.MissionAnalysis.Resource.Generation.SolarArray.Shadow.Search do
  @moduledoc false
  alias Orbital.Astro.{EarthOrientation.Matrix, SphericalScene}
  alias Orbital.Attitude.Articulation
  alias Orbital.MissionAnalysis.Resource.Generation.SolarArray
  alias SolarArray.{Shadow, Drive}
  alias Orbital.MissionAnalysis.{Budget, Native, Resource.NativeGrid}

  # A parent command is issued once, on the original cadence. Child
  # midpoints and endpoints sample the very same continuous joint moves.
  def run(solar, intervals, sample, cache, batch \\ nil) do
    states = Map.new(solar[:drives] || %{}, fn {id, d} -> {id, Articulation.initial(d)} end)

    initial = %{
      cache: cache,
      left: solar.search["max_evaluations"],
      events: [],
      states: states,
      prev: nil,
      plans: []
    }

    result =
      Enum.reduce(intervals, initial, fn {seg, a, b}, ctx ->
        f = fn t, ctx ->
          if ctx.left <= 0, do: throw({:shadow_search, ctx.cache})
          {input, cache} = sample.(seg, t, ctx.cache)

          with {:ok, env} <- SphericalScene.environment_at(solar.scene, input.spacecraft_state),
               {:ok, sun, _, fraction, _, _} <-
                 SolarArray.illumination(input.spacecraft_state, env, solar) do
            {SolarArray.body_rotation(input.pointing.quaternion), sun, fraction > 0,
             %{ctx | cache: cache, left: ctx.left - 1}}
          else
            _ -> throw({:shadow_search, cache})
          end
        end

        {plans, ctx} =
          if map_size(states) > 0 do
            {r, sun, _, ctx} = f.(a + (b - a) / 2, ctx)

            plans =
              Map.new(solar.drives, fn {id, d} ->
                override = get_in(seg.mode, ["parameters", "array_commands", id])

                {id,
                 Articulation.advance(Drive.inertial(d, r), ctx.states[id], sun, b - a, override)}
              end)

            {plans,
             %{
               ctx
               | states: Map.new(plans, fn {id, p} -> {id, p.final} end),
                 plans: [{a, b, plans} | ctx.plans]
             }}
          else
            {%{}, ctx}
          end

        flags = fn t, ctx ->
          {r, sun, visible, ctx} = f.(t, ctx)

          if visible do
            angles =
              Map.new(plans, fn {id, p} ->
                {id, Enum.map(p.moves, &elem(Articulation.at(&1, t - a), 0))}
              end)

            {Shadow.flags(solar.shadow, Matrix.rotate(Matrix.transpose(r), sun), angles), ctx}
          else
            {List.duplicate(false, length(solar.panels)), ctx}
          end
        end

        scan(solar, seg, flags, a, b, ctx, batch)
      end)

    Budget.count_stage("shadow_search_samples", solar.search["max_evaluations"] - result.left)
    Budget.count_stage("shadow_edges", length(result.events))

    {Enum.sort_by(result.events, &{&1["epoch_s"], &1["panel"]}), Enum.reverse(result.plans),
     result.cache}
  end

  defp scan(solar, seg, flags, a, b, ctx, batch) do
    c = solar.search
    n = max(1, ceil((b - a) / c["max_check_step_s"]))
    if n > ctx.left, do: throw({:shadow_search, ctx.cache})

    {first, ctx} =
      case ctx.prev do
        {^seg, ^a, last} -> {last, ctx}
        _ -> flags.(a, ctx)
      end

    grid = grid(batch, solar, seg, a, b, n, ctx)

    {_, last, ctx} =
      Enum.reduce(1..n, {a, first, ctx}, fn k, {lo, prev, ctx} ->
        hi = if k == n, do: b, else: a + (b - a) * k / n

        {next, ctx} =
          if grid && k < n do
            if ctx.left <= 0 or
                 ctx.cache.resource.evaluations >= ctx.cache.resource.policy.max_evaluations,
               do: throw({:shadow_search, ctx.cache})

            Budget.charge!("resource")
            mask = elem(grid, k - 1)

            next =
              for i <- 0..(length(solar.panels) - 1),
                  do: Bitwise.band(mask, Bitwise.bsl(1, i)) != 0

            charged = update_in(ctx.cache.resource.evaluations, &(&1 + 1))
            {next, %{charged | left: ctx.left - 1}}
          else
            flags.(hi, ctx)
          end

        ctx =
          if next == prev do
            ctx
          else
            Enum.reduce(Enum.with_index(prev), ctx, fn {old, i}, ctx ->
              if Enum.at(next, i) == old do
                ctx
              else
                {x, y, ctx} =
                  bisect(flags, i, old, lo, hi, c["time_tolerance_s"], c["max_iterations"], ctx)

                event = %{
                  "panel" => Enum.at(solar.panels, i).id,
                  "kind" => if(old, do: "exit", else: "entry"),
                  "lower_s" => x,
                  "upper_s" => y,
                  "epoch_s" => x + (y - x) / 2
                }

                %{ctx | events: [event | ctx.events]}
              end
            end)
          end

        {hi, next, ctx}
      end)

    %{ctx | prev: {seg, b, last}}
  end

  # The prepared battery certifies the sampler and scene. NativeGrid.pose
  # additionally checks the original phase clock. The right endpoint may
  # already belong to another phase, so keep both ends and bisection scalar.
  defp grid(
         {source, radii, panels, cells},
         solar,
         %{phase: "hold", mode: mode} = seg,
         a,
         b,
         n,
         ctx
       )
       when n in 8..8193 and not is_nil(mode) do
    with true <-
           n <= ctx.left and
             ctx.cache.resource.evaluations + n <= ctx.cache.resource.policy.max_evaluations,
         :enabled <- Budget.replay_gate(n),
         {:fixed, q} <- NativeGrid.pose(seg, solar.scene.frame),
         true <- a + (b - a) * (n - 1) / n < b,
         times = for(k <- 1..(n - 1), into: <<>>, do: <<a + (b - a) * k / n::float-native>>),
         {masks, skipped} <-
           Native.KernelV11.shadow_grid(
             source,
             times,
             radii,
             SolarArray.body_rotation(q),
             panels,
             cells
           ) do
      Budget.count_stage("shadow_grid_samples", n - 1)
      Budget.count_stage("shadow_grid_clear", skipped)
      List.to_tuple(masks)
    else
      _ -> nil
    end
  rescue
    _ in [ArgumentError, ArithmeticError, ErlangError] -> nil
  end

  defp grid(_, _, _, _, _, _, _), do: nil

  defp bisect(_, _, _, a, b, tol, _, ctx) when b - a <= tol, do: {a, b, ctx}

  defp bisect(f, i, old, a, b, tol, n, ctx) do
    m = a + (b - a) / 2
    if n == 0 or m == a or m == b, do: throw({:shadow_search, ctx.cache})
    {flags, ctx} = f.(m, ctx)

    if Enum.at(flags, i) == old,
      do: bisect(f, i, old, m, b, tol, n - 1, ctx),
      else: bisect(f, i, old, a, m, tol, n - 1, ctx)
  end
end
