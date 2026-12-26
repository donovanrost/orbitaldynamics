alias Orbital.Conjunction.{Cdm, Covariance, Pc3DNative}
alias Orbital.Foundation.{Epoch, Frame, StateVector}
dir = "test/fixtures/cara/"
bytes = File.read!(dir <> "messages.json.gz") |> :zlib.gunzip() |> JSON.decode!()
refs = JSON.decode!(File.read!(dir <> "pc3d.json"))["cases"]
rows = JSON.decode!(File.read!(dir <> "offset_variation.json"))["cases"]

for row <- rows do
  id = row["id"]
  ref = refs[id]
  r = row["radius_km"]

  [{p, a}, {s, b}] =
    if row["objects"] do
      Enum.with_index(row["objects"], fn o, i ->
        [x, y, z, v, w, u] = o["state"]

        {StateVector.new!({x, y, z}, {v, w, u}, Epoch.new!(0), Frame.earth_inertial_j2000()),
         {:inertial, if(ref, do: Enum.at(ref["covariances"], i), else: o["covariance"])}}
      end)
    else
      {:ok, m} = Orbital.Ccsds.Cdm.decode(bytes[id], profile: :producer)
      {:ok, {p, a, s, b, _, _}} = Cdm.inputs(m, radius_km: r, offset_variation: true)
      [{p, a}, {s, b}]
    end

  pack = fn x, c ->
    {:ok, c} = Covariance.full(c, x)

    Enum.map(
      Tuple.to_list(x.position_km) ++ Tuple.to_list(x.velocity_km_s) ++ List.flatten(c),
      &(&1 * 1.0)
    )
  end

  pa = pack.(p, a)
  sb = pack.(s, b)

  if "usage" in System.argv() do
    # Median repeated dirty-CPU call time per input, including NIF dispatch.
    call = fn -> Pc3DNative.usage(pa, sb, r) end
    result = call.()

    times =
      for _ <- 1..31 do
        {ns, ^result} = :timer.tc(call, :nanosecond)
        ns
      end

    IO.puts(JSON.encode!(Map.merge(result, %{id: id, us: Enum.at(Enum.sort(times), 15) / 1000})))
  else
    half = ref["half_s"]

    window =
      if half do
        {-half * 1.0, half * 1.0}
      else
        {:ok, n} = Orbital.Conjunction.assess(p, a, s, b, r)

        case n.coppola_bounds_s do
          {l, h} -> {l + n.linear_tca_offset_s, h + n.linear_tca_offset_s}
          _ -> {-1.0, 1.0}
        end
      end

    for mode <- [:lebedev_5810, :adaptive] do
      {us, out} =
        :timer.tc(fn ->
          Pc3DNative.calculate(
            pa,
            sb,
            r,
            window,
            half != nil,
            8192,
            %{adaptive: mode == :adaptive, profile: true}
          )
        end)

      {pop, sphere} = out.profile_ns

      IO.puts(
        JSON.encode!(%{
          id: id,
          us: us,
          mode: mode,
          work: out.work,
          steps: out.steps,
          setup: out.setup_ns / 1000,
          fallback: out.fallback_ns / 1000,
          failed_trial: out.failed_ns / 1000,
          peak_time: out.t_peak_s,
          rotated: out.reoriented,
          nc: out.nc,
          error: if(ref, do: out.nc / ref["nc"] - 1),
          reason: out.reason,
          eval: out.evaluations,
          iter: out.pop_iterations,
          fail: out.pop_failures,
          refine: out.refinements,
          pop: pop / 1000,
          sphere: sphere / 1000,
          peaks: out.peaks,
          valleys: out.valleys,
          edge: out.edge,
          segment: Tuple.to_list(out.segment_s),
          duration: Tuple.to_list(out.duration_s),
          nodes: out.average_nodes
        })
      )
    end
  end
end
