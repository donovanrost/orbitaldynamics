defmodule Orbital.Astro.ForceModels.GravityField.Tides do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation.{Interpolation, Matrix, Timeline}
  alias Orbital.Astro.Environment.Ephemeris
  alias Orbital.Astro.ForceModels.GravityField.{Solid, TideTable, Native}
  alias Orbital.Astro.ForceModels.GravityField.Kernel, as: FieldKernel
  alias Orbital.Astro.Tides.Arguments
  alias Orbital.Foundation.{Epoch, TimeScale}
  @step 180
  @keys [
    :coefficient_epoch,
    :solid,
    :solid_pole,
    :ocean_pole,
    :ocean,
    :assume_tide_system,
    :evaluation
  ]

  def prepare(p, nil), do: {:ok, p}

  def prepare(%{orientation: {:iers, timeline, epoch}, description: d} = p, opts) do
    unless Keyword.keyword?(opts) and Keyword.keys(opts) -- @keys == [] and
             match?(%Epoch{scale: :tt}, opts[:coefficient_epoch]),
           do: fail(:invalid_tide_options)

    mode =
      Keyword.get(
        opts,
        :evaluation,
        if(opts[:solid] || opts[:ocean] || is_struct(opts[:ocean_pole], TideTable),
          do: :interpolated,
          else: :direct
        )
      )

    pole = Keyword.get(opts, :solid_pole, false)
    unless mode in [:direct, :interpolated] and is_boolean(pole), do: fail(:invalid_tide_options)
    {bodies, offset, step2, solid} = solid(opts[:solid], d.tide_system, opts[:assume_tide_system])
    ocean = table(opts[:ocean], :ocean, d)
    desai = table(opts[:ocean_pole], :desai, d)
    if (pole or desai != nil) and timeline.source == :nominal, do: fail(:measured_eop_required)
    if bodies == [] and not pole and is_nil(ocean) and is_nil(desai), do: fail(:empty_tide_model)

    initial =
      cond do
        solid -> {4, 3}
        pole or desai == :degree2 -> {2, 1}
        true -> {0, 0}
      end

    {n, m} =
      Enum.reduce([ocean, desai], initial, fn
        %TideTable{description: a}, {n, m} -> {max(n, a.degree), max(m, a.order)}
        _, acc -> acc
      end)

    desc = %{
      coefficient_epoch_tt_s: Epoch.to_seconds(opts[:coefficient_epoch]),
      degree: n,
      order: m,
      evaluation:
        if(mode == :direct,
          do: :direct,
          else: %{method: :lagrange, points: 6, tt_step_s: @step, boundary: :direct}
        ),
      solid: solid,
      solid_pole: pole,
      ocean_pole: describe(desai),
      ocean: describe(ocean),
      pole_model: :iers_2018_secular,
      partials: :analytic
    }

    t = %{
      # Each preparation owns an immutable set of sources and a unique
      # cache namespace. The reference never enters checkpoint evidence.
      id: make_ref(),
      timeline: timeline,
      scale: epoch.scale,
      bodies: bodies,
      offset: offset,
      step2: step2,
      pole: pole,
      ocean: ocean,
      desai: desai,
      degree: n,
      order: m,
      radius: d.radius_km,
      mu: d.mu_km3_s2,
      mode: mode,
      base:
        if(p.module == Native,
          do: FieldKernel.prepare(%{}, n, m, d.radius_km, d.mu_km3_s2, d.layout) |> Native.pack()
        ),
      module: p.module
    }

    {:ok, p |> Map.put(:tides, t) |> Map.put(:description, Map.put(d, :tides, desc))}
  catch
    {:error, _} = error -> error
  end

  def prepare(_, _), do: {:error, :tides_require_iers_body_frame}
  defp fail(e), do: throw({:error, e})
  defp describe(%TideTable{description: d}), do: d
  defp describe(x), do: x
  defp table(nil, _, _), do: nil
  defp table(:degree2, :desai, _), do: :degree2

  defp table(%TideTable{description: %{model: kind}} = t, kind, d),
    do: TideTable.bind(t, d.mu_km3_s2, d.radius_km)

  defp table(_, kind, _), do: fail({:invalid_tide_table, kind})

  defp solid(nil, _, nil), do: {[], 0.0, false, nil}

  defp solid(opts, system, assume) do
    unless Keyword.keyword?(opts) and Keyword.keys(opts) -- [:sun, :moon, :step2] == [] and
             is_boolean(Keyword.get(opts, :step2, true)),
           do: fail(:invalid_solid_tide)

    if assume != nil and system != :unknown, do: fail(:unexpected_tide_assumption)
    effective = if system == :unknown, do: assume, else: system
    unless effective in [:zero_tide, :tide_free], do: fail(:unsupported_tide_system)
    offset = if effective == :zero_tide, do: -Solid.permanent(), else: 0.0
    step2 = Keyword.get(opts, :step2, true)

    bodies =
      for {key, id} <- [sun: 10, moon: 301] do
        case opts[key] do
          {%Ephemeris{target: ^id, observer: 399, axes: :eci_j2000} = h, gm, label}
          when is_number(gm) and gm > 0 and is_binary(label) ->
            if String.trim(label) == "", do: fail({:invalid_tide_body, key})
            {h, gm, label}

          _ ->
            fail({:invalid_tide_body, key})
        end
      end

    sources =
      for {h, gm, label} <- bodies,
          do: %{target: h.target, positions: h.identity, gm_km3_s2: gm, gm_source: label}

    {bodies, offset, step2,
     %{
       model: :iers_2010_anelastic,
       step2: step2,
       tables_sha256: Solid.digest(),
       bodies: sources,
       assumed_tide_system: assume,
       tide_system: effective,
       added_c20: offset,
       tdb_model: :circular_179
     }}
  end

  def sample(t, time) do
    with {:ok, r, x, y} <- Timeline.tide_at(t.timeline, Epoch.new!(time, t.scale)),
         tt = Epoch.to_seconds(r.tt),
         tdb = if(t.scale == :tdb, do: time, else: TimeScale.tt_to_tdb(tt)),
         :ok <- coverage(t.bodies, tdb) do
      {:ok, {Matrix.multiply(r.from_tirs, r.to_tirs), tt, Epoch.to_seconds(r.ut1), x, y, tdb}}
    end
  end

  defp coverage([], _), do: :ok
  defp coverage([{h, _, _} | rest], tdb) when tdb >= h.lo and tdb <= h.hi, do: coverage(rest, tdb)

  defp coverage([{h, _, _} | _], tdb),
    do: {:error, {:outside_ephemeris_coverage, h.target, h.observer, tdb}}

  def inputs(t, {matrix, tt, ut1, x, y, tdb}) do
    {xs, ys} = Arguments.secular_pole(tt)
    wobble = {x * 648_000 / :math.pi() - xs, ys - y * 648_000 / :math.pi()}
    args = if t.step2 or t.ocean != nil, do: Arguments.at(:conventional, tt, ut1)

    bodies =
      for {h, gm, _} <- t.bodies, do: {Matrix.rotate(matrix, Ephemeris.position(h, tdb)), gm}

    low =
      if bodies == [],
        do: %{},
        else: Solid.terms(bodies, t.radius, t.mu, t.offset, if(t.step2, do: args))

    low = if t.pole, do: pole(low, Solid.pole(wobble)), else: low
    low = if t.desai == :degree2, do: pole(low, Solid.ocean_pole(wobble)), else: low

    tables =
      for {%TideTable{} = table, arg} <- [{t.ocean, args}, {t.desai, wobble}], do: {table, arg}

    {low, tables}
  end

  defp pole(map, {c, s}), do: Solid.add(map, {2, 1}, c, s)

  def terms({low, tables}) do
    Enum.reduce(tables, low, fn {table, arg}, acc ->
      Map.merge(acc, TideTable.terms(table, arg), fn _, {x, y}, {u, v} -> {x + u, y + v} end)
    end)
  end

  # Differentiation and spatial evaluation are linear in C,S. The stencil
  # therefore operates on derivative channels at the current position.
  defp node(%{module: Native} = t, sample, mode) do
    native_node(t, inputs(t, sample), mode)
  end

  defp node(t, sample, mode),
    do: FieldKernel.prepare(terms(inputs(t, sample)), t.degree, t.order, t.radius, t.mu, mode)

  def native_node(t, {low, tables}, mode) do
    coeff = for {{n, m}, {c, s}} <- low, do: {n, m, c, s}

    waves =
      for {table, arg} <- tables,
          {block, {x, y}} <- Enum.zip(table.blocks, TideTable.factors(table, arg)),
          do: {table.description.degree, table.description.order, block, x, y}

    {base, n, m, r} = Map.fetch!(t.base, mode)
    layout = {t.degree, t.order, t.mu * 1.0, r, mode == :partials}

    data =
      if t.degree <= 60 and length(waves) <= 64,
        do: Native.tide_node_small(layout, base, coeff, waves),
        else: Native.tide_node(layout, base, coeff, waves)

    %{mode => {data, n, m, r}}
  end

  def evaluate(%{mode: :direct} = t, sample, r, mode),
    do: apply(t.module, mode, [node(t, sample, mode), r])

  def evaluate(t, sample, r, mode) do
    {i, weights, _} = Interpolation.stencil(elem(sample, 1), 0, @step)
    key = {t.id, mode}

    case Process.get(__MODULE__) do
      {^key, ^i, _, nodes} -> combine(Enum.zip(nodes, weights), t.module, mode, r)
      {^key, _, cache, _} -> interpolate(t, sample, r, mode, i, weights, key, cache)
      _ -> interpolate(t, sample, r, mode, i, weights, key, %{})
    end
  end

  # On a miss retain just the six nodes around this interval. Their
  # absolute TT indices are independent of query order and shard start.
  defp interpolate(t, sample, r, mode, i, weights, key, cache) do
    case stencil(t, i - 2, weights, mode, cache, [], %{}) do
      :boundary ->
        apply(t.module, mode, [node(t, sample, mode), r])

      {nodes, new} ->
        Process.put(__MODULE__, {key, i, new, Enum.map(nodes, &elem(&1, 0))})
        combine(nodes, t.module, mode, r)
    end
  end

  defp stencil(_, _, [], _, _, nodes, new), do: {Enum.reverse(nodes), new}

  defp stencil(t, i, [w | ws], mode, cache, nodes, new) do
    k =
      case cache do
        %{^i => existing} ->
          existing

        _ ->
          case sample(%{t | scale: :tt}, i * @step) do
            {:ok, s} -> node(t, s, mode)
            _ -> nil
          end
      end

    if k,
      do: stencil(t, i + 1, ws, mode, cache, [{k, w} | nodes], Map.put(new, i, k)),
      else: :boundary
  end

  defp combine([{k, _} | _] = nodes, Native, mode, {x, y, z} = r) do
    {_, n, m, radius} = Map.fetch!(k, mode)

    if n <= 122 do
      blocks = for {node, w} <- nodes, do: {elem(Map.fetch!(node, mode), 0), w}

      Native.interpolate_tides(
        blocks,
        {n, m, radius},
        {x * 1.0, y * 1.0, z * 1.0},
        mode == :partials
      )
    else
      weighted(nodes, Native, mode, r)
    end
  rescue
    ArgumentError -> {:error, {:invalid_state, :position_km}}
  end

  defp combine(nodes, module, mode, r), do: weighted(nodes, module, mode, r)

  defp weighted(nodes, module, mode, r) do
    Enum.reduce_while(
      nodes,
      if(mode == :acceleration,
        do: {0.0, 0.0, 0.0},
        else: {0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0}
      ),
      fn {kernel, w}, sum ->
        case apply(module, mode, [kernel, r]) do
          {:error, _} = error -> {:halt, error}
          a -> {:cont, add(sum, a, w)}
        end
      end
    )
  end

  def add({a, b, c}, {x, y, z}, w), do: {a + w * x, b + w * y, c + w * z}

  def add({a, b, c, d, e, f, g, h}, {x, y, z, u, v, p, q, r}, w),
    do: {a + w * x, b + w * y, c + w * z, d + w * u, e + w * v, f + w * p, g + w * q, h + w * r}
end
