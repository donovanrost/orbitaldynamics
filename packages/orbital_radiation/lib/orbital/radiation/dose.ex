defmodule Orbital.Radiation.Dose do
  @moduledoc """
  SHIELDOSE-2 absorbed dose in rad of the selected detector. Prepare once per
  shield grid and detector. Fold omnidirectional differential fluences in
  cm⁻² MeV⁻¹. The sphere result includes both hemispheres.

  See the package README for the database sources, grids and limitations.
  """
  alias Orbital.Artifact.CanonicalTerm
  alias Orbital.Radiation.Native
  @proton "22b2f20bc73c8cdde083c351ea7f93ad9e52042546c4c5dda5c348411ca3cf8c"
  @electron "ff618dfadd5a6a368e289d3be4b0f21c3e4cf2e32b27baf7f5769036819320bd"
  @detectors [
    :aluminum,
    :graphite,
    :silicon,
    :air,
    :bone,
    :caf2,
    :gaas,
    :lif,
    :sio2,
    :tissue,
    :water
  ]
  @modes [:none, :attenuation, :attenuation_neutron]
  @geometries [:semi_infinite, :finite_slab, :solid_sphere]
  @components [:electron, :bremsstrahlung, :proton, :total]
  @enforce_keys [:resource, :depths_g_cm2, :depths_mm_al, :provenance]
  defstruct @enforce_keys

  @doc "Check the exact bytes of PROTBAS2.DAT and ELBRBAS2.DAT and parse both once."
  def tables!(proton, electron) do
    for {data, pin} <- [{proton, @proton}, {electron, @electron}] do
      unless Base.encode16(:crypto.hash(:sha256, data), case: :lower) == pin,
        do: raise(ArgumentError, "SHIELDOSE-2 database SHA-256 mismatch")
    end

    %{
      resource: Native.dose_tables(proton, electron),
      pins: %{"proton" => @proton, "electron" => @electron}
    }
  end

  @doc "Prepare an immutable response. Energy grids are {minimum MeV, maximum MeV, count}."
  def prepare!(tables, opts) do
    opts =
      Keyword.validate!(opts, [
        :depths,
        :depth_unit,
        :detector,
        nuclear: :none,
        electron_grid: {0.04, 6.99984375, 1001},
        proton_grid: {0.1, 400.0, 1001}
      ])

    unit = Keyword.fetch!(opts, :depth_unit)
    det = Keyword.fetch!(opts, :detector)
    mode = opts[:nuclear]

    unless det in @detectors and mode in @modes and unit in [:g_cm2, :mm_al],
      do: raise(ArgumentError, "invalid detector, nuclear option or depth unit")

    depths = positive_grid!(Keyword.fetch!(opts, :depths))
    z = if unit == :mm_al, do: Enum.map(depths, &(&1 * 0.27)), else: depths

    unless length(z) in 3..1000 and List.last(z) <= 50,
      do: raise(ArgumentError, "expected 3 to 1000 depths up to 50 g/cm²")

    eg = grid!(opts[:electron_grid], 0.005, 50.0)
    pg = grid!(opts[:proton_grid], 0.01, 10000.0)

    resource =
      Native.dose_prepare(
        tables.resource,
        Enum.find_index(@detectors, &(&1 == det)),
        1 + Enum.find_index(@modes, &(&1 == mode)),
        z,
        eg,
        pg
      )

    %__MODULE__{
      resource: resource,
      depths_g_cm2: z,
      depths_mm_al: if(unit == :mm_al, do: depths, else: Enum.map(z, &(&1 / 0.27))),
      provenance:
        identify("shieldose2", %{
          "model" => "shieldose2_v2_10",
          "sha256" => tables.pins,
          "detector" => Atom.to_string(det),
          "nuclear" => Atom.to_string(mode),
          "depths_g_cm2" => z,
          "electron" => Tuple.to_list(eg),
          "proton" => Tuple.to_list(pg),
          "sphere" => "full_4pi",
          "brems_ratio_order" => "corrected",
          "proton_endpoint" => "log_continuation"
        })
    }
  end

  @doc false
  def identify(prefix, fields),
    do: Map.put(fields, "ref", prefix <> "@sha256:" <> CanonicalTerm.digest!(fields))

  defp grid!({a, b, n}, lo, hi)
       when is_number(a) and is_number(b) and a >= lo and a < b and b <= hi and is_integer(n) and
              n in 3..4097,
       do: {a * 1.0, b * 1.0, n}

  defp grid!(_, _, _), do: raise(ArgumentError, "invalid integration grid")

  defp positive_grid!([_ | _] = values) do
    {grid, _} =
      Enum.map_reduce(values, 0, fn x, prev ->
        unless is_number(x) and x * 1.0 > prev,
          do: raise(ArgumentError, "expected positive increasing grid")

        {x * 1.0, x * 1.0}
      end)

    grid
  end

  defp positive_grid!(_), do: raise(ArgumentError, "empty grid")

  @doc """
  Fold a list of labelled sources. Each source has a label and either
  `:fluence` from Spectrum.fluence/1 or `:species`, `:energies_mev` and
  `:differential_fluence`. Set `truncate: true` to allow support outside
  the prepared grid. Each source is integrated and converted to a sphere
  independently, then added to the total.
  """
  def fold(%__MODULE__{} = prepared, [_ | _] = sources, opts \\ []) do
    opts = Keyword.validate!(opts, truncate: false)
    results = Enum.map(sources, &source(prepared, &1, opts[:truncate]))

    %{
      depths_mm_al: prepared.depths_mm_al,
      depths_g_cm2: prepared.depths_g_cm2,
      dose_rad: sum(results),
      sources: results,
      provenance:
        identify("dose", %{
          "response" => prepared.provenance,
          "sources" => Enum.map(results, & &1.provenance["ref"])
        })
    }
  end

  @doc false
  def sum([first | others]) do
    Enum.reduce(others, first.dose_rad, fn r, acc ->
      for g <- @geometries, into: %{} do
        {g,
         for(
           k <- @components,
           into: %{},
           do: {k, Enum.zip_with(acc[g][k], r.dose_rad[g][k], &+/2)}
         )}
      end
    end)
  end

  defp input(%{fluence: %{bins: bins, provenance: %{"species" => species}} = f} = source) do
    kind =
      case species do
        "electron" -> :electron
        "proton" -> :proton
        _ -> raise ArgumentError, "unknown map species"
      end

    duration = Map.get(source, :duration_s, f.duration_s)
    unless is_number(duration) and duration > 0, do: raise(ArgumentError, "invalid duration")
    scale = duration / f.duration_s

    meta = %{
      "model" => f.provenance,
      "duration_s" => duration,
      "sampled_s" => f.duration_s,
      "starts_at" => epoch(f[:starts_at]),
      "ends_at" => epoch(f[:ends_at]),
      "quadrature" => to_string(f[:quadrature]),
      "coverage_s" =>
        Map.new(
          [:valid, :below_map, :outside_l_range, :trace_failed, :missing_endpoint],
          fn status ->
            {Atom.to_string(status),
             Enum.map(bins, &Map.get(&1.differential_seconds, status, 0.0))}
          end
        )
    }

    {kind, Enum.map(bins, & &1.energy_mev), Enum.map(bins, &(&1.differential_fluence * scale)),
     meta}
  end

  defp input(%{species: k, energies_mev: e, differential_fluence: d})
       when k in [:electron, :proton], do: {k, e, d, nil}

  defp input(_), do: raise(ArgumentError, "expected a differential fluence source")

  defp epoch(nil), do: nil

  defp epoch(t),
    do: %{
      "scale" => Atom.to_string(t.scale),
      "seconds" => t.seconds,
      "femtoseconds" => t.femtoseconds
    }

  defp source(m, %{label: label} = source, truncate) do
    {kind, energies, values, meta} = input(source)
    es = positive_grid!(energies)

    unless is_list(values) and length(values) == length(es) and Enum.all?(values, &is_number/1),
      do: raise(ArgumentError, "one differential fluence per energy required")

    clipped = for {e, v} <- Enum.zip(es, values), v < 0, do: e
    if is_nil(meta) and clipped != [], do: raise(ArgumentError, "negative differential fluence")
    fs = Enum.map(values, &max(0.0, &1 * 1.0))
    left = length(Enum.take_while(fs, &(&1 == 0)))

    right =
      if left == length(fs), do: 0, else: length(Enum.take_while(Enum.reverse(fs), &(&1 == 0)))

    support = Enum.slice(fs, left, length(fs) - left - right)
    [lo, hi, _] = m.provenance[Atom.to_string(kind)]
    outside = support != [] and (Enum.at(es, left) < lo or Enum.at(es, -1 - right) > hi)
    if outside and not truncate, do: raise(ArgumentError, "nonzero fluence outside prepared grid")
    gaps = Enum.count(support, &(&1 == 0))
    if gaps > 0 and is_nil(meta), do: raise(ArgumentError, "interior zero in external spectrum")

    {fs, isolated} =
      cond do
        length(support) == 1 and is_nil(meta) -> raise ArgumentError, "isolated positive fluence"
        length(support) == 1 or gaps > 0 -> drop_isolated(es, fs)
        true -> {fs, []}
      end

    {curves, counts, windows} = Native.dose_fold(m.resource, kind == :electron, es, fs)
    {dose, flags} = components(curves, counts)

    %{
      label: label,
      species: kind,
      dose_rad: dose,
      provenance:
        identify("dose_source", %{
          "label" => to_string(label),
          "species" => Atom.to_string(kind),
          "response_ref" => m.provenance["ref"],
          "map" => meta,
          "energies_mev" => es,
          "fluence_sha256" => CanonicalTerm.digest!(values),
          "clipped_mev" => clipped,
          "clipped_count" => length(clipped),
          "isolated_mev" => isolated,
          "isolated_count" => length(isolated),
          "trimmed" => [left, right],
          "gap_bins" => gaps,
          "dropped_gap_fraction" =>
            cond do
              length(support) == 1 -> 1.0
              gaps > 0 -> gap_fraction(Enum.slice(es, left, length(support)), support)
              true -> 0.0
            end,
          "truncated" => outside,
          "windows_mev" => Enum.map(windows, &Tuple.to_list/1),
          "sphere_flags" =>
            Enum.map(flags, fn {component, status} ->
              %{"component" => Atom.to_string(component), "status" => Atom.to_string(status)}
            end)
        })
    }
  end

  defp drop_isolated(es, fs) do
    neighbors = Enum.chunk_every([0.0 | fs] ++ [0.0], 3, 1, :discard)

    {values, removed} =
      Enum.map_reduce(Enum.zip(es, neighbors), [], fn
        {e, [a, v, b]}, acc when v > 0 and a == 0 and b == 0 -> {0.0, [e | acc]}
        {_, [_, v, _]}, acc -> {v, acc}
      end)

    {values, Enum.reverse(removed)}
  end

  defp gap_fraction(es, fs) do
    {missing, total} =
      Enum.zip(es, fs)
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.reduce({0.0, 0.0}, fn [{a, x}, {b, y}], {lost, sum} ->
        area = (b - a) * (x + y)
        {if(x == 0 or y == 0, do: lost + area, else: lost), sum + area}
      end)

    missing / total
  end

  defp components([s, a], [n]) do
    zeros = List.duplicate(0.0, length(s))

    {geometry([a, a, s], fn p ->
       %{electron: zeros, bremsstrahlung: zeros, proton: p, total: p}
     end), flags(:proton, s, n)}
  end

  defp components([s, a, b, t, c, d], [n, k]) do
    zeros = List.duplicate(0.0, length(s))

    result =
      geometry([{a, c}, {b, d}, {s, t}], fn {e, br} ->
        %{electron: e, bremsstrahlung: br, proton: zeros, total: Enum.zip_with(e, br, &+/2)}
      end)

    {result, flags(:electron, s, n) ++ flags(:bremsstrahlung, t, k)}
  end

  defp geometry(rows, fun),
    do: Map.new(Enum.zip(@geometries, rows), fn {g, r} -> {g, fun.(r)} end)

  defp flags(kind, s, n) do
    fallback = if n < 3, do: [{kind, elem({:zero, :flat, :two_point}, n)}], else: []
    if Enum.any?(s, &(&1 < 0)), do: [{kind, :negative_use_denser_grid} | fallback], else: fallback
  end
end
