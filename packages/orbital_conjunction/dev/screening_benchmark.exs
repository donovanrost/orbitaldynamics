# Each invocation measures one stage. Use /usr/bin/time -l for the build stage.
alias Orbital.Conjunction.{Cdm, Screening}
alias Screening.{Assessment, Events, ReportSpec}
alias Orbital.Foundation.Epoch

[stage, count] = System.argv()
n = String.to_integer(count)

template =
  :json.decode(:zlib.gunzip(File.read!("test/fixtures/cara/messages.json.gz")))
  |> Enum.min()
  |> elem(1)

{:ok, p} =
  Screening.Policy.parse(JSON.decode!(File.read!("test/fixtures/example_screening_policy.json")))

opts = [source: "synthetic CARA-derived benchmark", analysis_epoch: Epoch.new!(0, :tai)]

files = fn ->
  for i <- 0..(n - 1) do
    name = Integer.to_string(i)

    tca =
      ~U[2020-01-01 00:00:00Z]
      |> DateTime.add(div(i, 8) * 3600 + rem(i, 8))
      |> DateTime.to_iso8601()

    {name,
     template
     |> String.replace(~r/^MESSAGE_ID\s*=.*$/m, "MESSAGE_ID = " <> name)
     |> String.replace(~r/^TCA\s*=.*$/m, "TCA = " <> tca)}
  end
end

task =
  case stage do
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
      fn -> Enum.each(input, fn {_, b} -> {:ok, _} = Orbital.Ccsds.Cdm.decode(b) end) end

    "adapter" ->
      input = files.()

      fn ->
        Enum.each(input, fn {_, b} ->
          {:ok, msg} = Orbital.Ccsds.Cdm.decode(b)
          {:ok, _} = Cdm.assess(msg, radius_km: 0.01)
        end)
      end

    "build" ->
      input = files.()

      fn ->
        {:ok, _run} = Screening.run(input, p, opts)
        :ok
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

samples = if stage == "build", do: 1, else: 3

trials =
  for _ <- 1..samples do
    :erlang.garbage_collect()
    {_, words0, _} = :erlang.statistics(:garbage_collection)
    {us, value} = :timer.tc(task)
    {_, words1, _} = :erlang.statistics(:garbage_collection)
    {us, value, div(words1 - words0, n)}
  end

{us, value, reclaimed} = trials |> Enum.sort() |> Enum.at(div(samples, 2))

IO.inspect(%{
  stage: stage,
  n: n,
  us_per_message: Float.round(us / n, 2),
  reclaimed_words_per_message: reclaimed,
  value: value
})
