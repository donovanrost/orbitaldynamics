# Run from the package with /usr/bin/time -l mix run dev/screening_benchmark.exs 1000
alias Orbital.Conjunction.{Cdm, Screening}
alias Orbital.Conjunction.Screening.{Assessment, Events, ReportSpec}
alias Orbital.Artifact.Encoding
alias Orbital.Foundation.Epoch

[n] = System.argv()
n = String.to_integer(n)

template =
  :json.decode(:zlib.gunzip(File.read!("test/fixtures/cara/messages.json.gz")))
  |> Enum.min()
  |> elem(1)

files =
  for i <- 0..(n - 1) do
    name = Integer.to_string(i)

    tca =
      ~U[2020-01-01 00:00:00Z]
      |> DateTime.add(div(i, 8) * 3600 + rem(i, 8))
      |> DateTime.to_iso8601()

    bytes =
      template
      |> String.replace(~r/^MESSAGE_ID\s*=.*$/m, "MESSAGE_ID = " <> name)
      |> String.replace(~r/^TCA\s*=.*$/m, "TCA = " <> tca)

    {name, bytes}
  end

{:ok, p} =
  Screening.Policy.parse(:json.decode(File.read!("test/fixtures/example_screening_policy.json")))

opts = [source: "synthetic CARA-derived benchmark", analysis_epoch: Epoch.new!(0, :tai)]

measure = fn label, func ->
  :erlang.garbage_collect()
  {us, value} = :timer.tc(func)
  IO.puts("#{label}: #{Float.round(us / n, 2)} us/CDM")
  value
end

measure.("decode", fn ->
  Enum.each(files, fn {_, b} -> {:ok, _} = Orbital.Ccsds.Cdm.decode(b) end)
end)

measure.("decode + Pc", fn ->
  Enum.each(files, fn {_, b} ->
    {:ok, m} = Orbital.Ccsds.Cdm.decode(b)
    {:ok, _} = Cdm.assess(m, radius_km: 0.01)
  end)
end)

{:ok, r} = measure.("complete build including digest", fn -> Screening.run(files, p, opts) end)
events = r.report["events"]
rows = Enum.flat_map(events, & &1["updates"])
{:ok, msg} = Orbital.Ccsds.Cdm.decode(template)
{:ok, tca} = Assessment.tai(msg.relative["TCA"])
{:ok, created} = Assessment.tai(msg.header.creation_date)

measure.("assessment from decoded input", fn ->
  for _ <- 1..n, reduce: :ok do
    :ok ->
      Assessment.build("sample", msg, created, tca, 0, p.fields, nil)
      :ok
  end
end)

measure.("group, one pair", fn -> length(Events.group(rows, p.fields["tca_tolerance_s"], 0)) end)

measure.("report digest", fn -> Encoding.content_digest(Map.delete(r.report, "report_sha256")) end)

[] = measure.("contract validation including digest", fn -> ReportSpec.issues(r.report, "$") end)
bytes = measure.("JSON serialization", fn -> byte_size(JSON.encode!(r.report)) end)
IO.inspect(%{messages: n, events: length(events), bytes: bytes})
