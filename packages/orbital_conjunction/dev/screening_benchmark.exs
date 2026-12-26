# Use /usr/bin/time -l in a fresh VM for each framed stage.
alias Orbital.Conjunction.{Cdm, Screening}
alias Screening.{Assessment, Events, ReportSpec}
alias Orbital.Foundation.Epoch

[stage, count | options] = System.argv()
n = String.to_integer(count)

workbook =
  :json.decode(:zlib.gunzip(File.read!("test/fixtures/cara/messages.json.gz")))
  |> Enum.sort()

templates = workbook |> Enum.map(&elem(&1, 1)) |> List.to_tuple()

template = elem(templates, 0)

fields = JSON.decode!(File.read!("test/fixtures/example_screening_policy.json"))

fields =
  if "off" in options,
    do: update_in(fields, ["diagnostics"], &Map.delete(&1, "pc3d")),
    else: fields

fields =
  if "floor0" in options,
    do: put_in(fields, ["diagnostics", "variation_pc_floor"], 0),
    else: fields

{template, fields} =
  if "candidates" in options do
    bytes =
      template
      |> String.replace(~r/^CCSDS_CDM_VERS.*$/m, "CCSDS_CDM_VERS = 2.0")
      |> String.replace("N/A", "UNKNOWN")
      |> String.replace("EPHEMERIS_NAME", "OBJECT_TYPE = DEBRIS\nEPHEMERIS_NAME")
      |> String.replace(~r/^COMMENT EXCLUSION_VOLUME_RADIUS.*$/m, "")
      |> String.replace("CD_AREA_OVER_MASS", "HBR = 6 [m]\nCD_AREA_OVER_MASS")

    fields =
      fields
      |> Map.put("caller_combined_m", 15)
      |> Map.update!("radius_sources", &(&1 ++ ["caller_combined"]))

    {bytes, fields}
  else
    {template, fields}
  end

fields =
  Enum.reduce(options, fields, fn
    "sweep", f ->
      Map.put(f, "radius_sensitivity", %{"pc3d" => "off"})

    "sweep3d", f ->
      Map.put(f, "radius_sensitivity", %{"pc3d" => "when_evaluated"})

    "nc", f ->
      put_in(f, ["diagnostics", "pc3d"], "always")

    "quality", f ->
      Map.put(f, "orbit_quality", %{
        "edition" => "cara_rev2",
        "checks" =>
          Map.new(
            ~w(geopotential_order ballistic_coefficient srp_coefficient od_span_bounds),
            &{&1, "warn"}
          )
      })

    _, f ->
      f
  end)

{:ok, p} =
  Screening.Policy.parse(
    if("always" in options, do: Map.delete(fields, "diagnostics"), else: fields)
  )

opts = [source: "synthetic CARA-derived benchmark", analysis_epoch: Epoch.new!(0, :tai)]

profile = if stage == "workbook" or "mixed" in options, do: :producer, else: :strict
opts = Keyword.put(opts, :cdm_profile, profile)

if stage == "workbook" do
  unless n in 1..length(workbook), do: raise("count must fit the workbook")
  input = Enum.take(workbook, n)

  [cold | warm] =
    for _ <- 1..7 do
      {us, {:ok, result}} = :timer.tc(fn -> Screening.run(input, p, opts) end)
      {us, result.report["report_sha256"]}
    end

  {cold_us, digest} = cold
  warm_us = Enum.map(warm, fn {us, ^digest} -> us end)
  IO.inspect(%{n: n, cold_us: cold_us, warm_us: warm_us, digest: digest}, charlists: :as_lists)
  System.halt(0)
end

generate = fn ->
  Stream.map(0..(n - 1), fn i ->
    name = Integer.to_string(i)

    tca =
      ~U[2020-01-01 00:00:00Z]
      |> DateTime.add(div(i, 8) * 3600 + rem(i, 8))
      |> DateTime.to_iso8601()

    bytes =
      if "mixed" in options do
        sample = elem(templates, rem(div(i, 2), tuple_size(templates)))

        if rem(i, 2) == 0 do
          sample
        else
          # Displace the second state along an inertial coordinate, leaving both velocities intact.
          [first, second] = String.split(sample, ~r/(?=^OBJECT\s*=\s*OBJECT2)/m, parts: 2)

          first <>
            Regex.replace(~r/^(X\s*=\s*)([-+0-9.Ee]+)/m, second, fn _, key, value ->
              {x, ""} = Float.parse(value)
              key <> Float.to_string(x + 1000.0)
            end)
        end
      else
        template
      end

    {name,
     bytes
     |> String.replace(~r/^MESSAGE_ID\s*=.*$/m, "MESSAGE_ID = " <> name)
     |> String.replace(~r/^TCA\s*=.*$/m, "TCA = " <> tca)}
  end)
end

files = fn -> Enum.to_list(generate.()) end

if stage in ~w(generate screen prebuilt verify replay) do
  [path, budget, workers] = Enum.take(options, -3)
  opts = opts ++ [workers: String.to_integer(workers), sort_bytes: String.to_integer(budget)]

  task =
    case stage do
      "generate" ->
        fn -> Enum.reduce(generate.(), 0, fn {_, b}, s -> s + byte_size(b) end) end

      "prebuilt" ->
        input = files.()
        :erlang.garbage_collect()

        fn ->
          {:ok, r} = Screening.run_to(input, p, opts, path)
          r.report["report_sha256"]
        end

      "screen" ->
        fn ->
          {:ok, r} = Screening.run_to(generate.(), p, opts, path)
          File.write!(path <> ".lock", JSON.encode!(r.lock))
          r.report["report_sha256"]
        end

      "verify" ->
        fn -> :ok = Screening.verify(path, sort_bytes: opts[:sort_bytes]) end

      "replay" ->
        lock = File.read!(path <> ".lock") |> JSON.decode!()

        fn ->
          {:ok, r} = Screening.replay_to(generate.(), p, opts, lock, path <> ".replay")
          r.report["report_sha256"]
        end
    end

  {us, result} = :timer.tc(task)
  IO.inspect({stage, n, budget, workers, us / n, result}, width: 180)
  System.halt(0)
end

task =
  case stage do
    "assumed" ->
      [first, second] = String.split(template, ~r/(?=^OBJECT\s*=\s*OBJECT2)/m, parts: 2)
      marker = (10 * 6_378_137.0) ** 2

      second =
        Regex.replace(~r/^(CR_R|CT_T|CN_N)\s*=.*$/m, second, fn _, key ->
          "#{key} = #{marker} [m**2]"
        end)

      {:ok, msg} = Orbital.Ccsds.Cdm.decode(template)
      {:ok, tca} = Orbital.Ccsds.Cdm.tca(msg)
      rules = Orbital.Astro.AssumedCovariance.bundled()
      {:ok, evidence} = Orbital.Astro.AssumedCovariance.evaluate(rules, 450, 500, 0.001, 89, 1)

      evidence =
        Map.merge(evidence, %{
          element_epoch: Epoch.add(tca, -86400),
          query_epoch: tca,
          frame: :rtn_of_object_at_query_epoch
        })

      {input, settings} =
        if "supplied" in options do
          {[{"sample", template}], opts}
        else
          {[{"sample", first <> second}],
           Keyword.put(opts, :assumed_covariance, %{{"sample", 1} => {:assumed, evidence}})}
        end

      fn -> Enum.each(1..n, fn _ -> {:ok, _} = Screening.run(input, p, settings) end) end

    "latency" ->
      fn ->
        generate.()
        |> Enum.map(fn {name, bytes} ->
          {:ok, msg} = Orbital.Ccsds.Cdm.decode(bytes, profile: profile)
          {:ok, tca} = Assessment.tai(msg.relative["TCA"])
          {:ok, created} = Assessment.tai(msg.header.creation_date)

          {us, _} =
            :timer.tc(fn -> Assessment.build(name, msg, created, tca, 0, p.fields, nil) end)

          {us, name}
        end)
        |> Enum.max()
      end

    "assess" ->
      {:ok, msg} = Orbital.Ccsds.Cdm.decode(template)
      {:ok, tca} = Assessment.tai(msg.relative["TCA"])
      {:ok, created} = Assessment.tai(msg.header.creation_date)

      fn ->
        Enum.each(1..n, fn _ ->
          Assessment.build("sample", msg, created, tca, 0, p.fields, nil)
        end)
      end

    "decode" ->
      input = files.()

      fn ->
        Enum.each(input, fn {_, b} -> {:ok, _} = Orbital.Ccsds.Cdm.decode(b, profile: profile) end)
      end

    "adapter" ->
      input = files.()

      fn ->
        Enum.each(input, fn {_, b} ->
          {:ok, msg} = Orbital.Ccsds.Cdm.decode(b, profile: profile)
          {:ok, _} = Cdm.assess(msg, radius_km: 0.01)
        end)
      end

    "build" ->
      input = files.()

      fn ->
        {:ok, run} = Screening.run(input, p, opts)
        run.report
      end

    other ->
      {:ok, %{report: report}} = Screening.run(files.(), p, opts)

      case other do
        "group" ->
          rows = Enum.flat_map(report["events"], & &1["updates"])
          fn -> length(Events.group(rows, p.fields["tca_tolerance_s"], 0)) end

        "digest" ->
          unsigned = Map.delete(report, "report_sha256")
          fn -> ReportSpec.digest(unsigned) end

        "validate" ->
          fn -> [] = ReportSpec.issues(report, "$") end

        "json" ->
          fn -> byte_size(JSON.encode!(report)) end

        "size" ->
          fn -> :erts_debug.flat_size(report) * :erlang.system_info(:wordsize) end
      end
  end

samples = if stage in ~w(build latency), do: 1, else: 3

trials =
  for _ <- 1..samples do
    :erlang.garbage_collect()
    {_, words0, _} = :erlang.statistics(:garbage_collection)
    {us, value} = :timer.tc(task)
    {_, words1, _} = :erlang.statistics(:garbage_collection)
    {us, value, div(words1 - words0, n)}
  end

{us, value, reclaimed} = trials |> Enum.sort() |> Enum.at(div(samples, 2))

value =
  if stage == "build" do
    flags =
      for e <- value["events"],
          u <- e["updates"],
          f <- u["flags"],
          String.starts_with?(f, "pc3d"),
          do: f

    reasons =
      for e <- value["events"],
          u <- e["updates"],
          reason <- u["recomputed"]["pc3d"]["trigger"] || [],
          do: reason

    {byte_size(JSON.encode!(value)), value["counts"]["diagnostics"], Enum.frequencies(flags),
     Enum.frequencies(reasons)}
  else
    value
  end

IO.inspect(%{
  stage: stage,
  n: n,
  us_per_message: Float.round(us / n, 2),
  reclaimed_words_per_message: reclaimed,
  value: value
})
