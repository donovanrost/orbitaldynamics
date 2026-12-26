# From orbital_campaign: mix run ../orbital_bench/dev/feedback.exs bulk 100000 [plan_count]
# Bulk counts emitted rows. Serialize also encodes and hashes every emitted row.
# Modes bulk, list, serialize, duplicates, validate and decode accept an optional
# --rich corpus. Run --parity separately from timing to hash length-prefixed
# canonical rows and the summary.
# Use list --malformed (after the size) to include invalid review inputs.
Code.require_file("../../orbital_campaign/test/support/feedback_corpus.ex", __DIR__)

defmodule FeedbackBench do
  alias Orbital.Campaign.FeedbackCorpus, as: Corpus
  alias Orbital.Activity.RealizedActivitySpec
  alias Orbital.Campaign.FeedbackInput
  alias Orbital.Timeline.Feedback

  defp sample(label) do
    if System.get_env("FEEDBACK_GC") do
      {collections, words, _} = :erlang.statistics(:garbage_collection)
      info = Process.info(self(), [:garbage_collection, :total_heap_size, :reductions])

      IO.inspect(
        {label, collections, words, info[:total_heap_size], info[:garbage_collection][:minor_gcs],
         info[:reductions]},
        label: "phase, collections, words reclaimed, heap words, minor GCs, reductions"
      )
    end
  end

  def run([mode, n | rest], monitor) do
    count = String.to_integer(n)

    {opts, sizes} =
      OptionParser.parse!(rest, strict: [rich: :boolean, parity: :boolean, malformed: :boolean])

    size = String.to_integer(List.first(sizes, n))
    rich? = Keyword.get(opts, :rich, false)
    parity? = opts[:parity]
    file = Path.join(System.tmp_dir!(), "feedback-#{System.pid()}.jsonl")

    try do
      plan = Corpus.plan(size, rich?)

      {normalize_us, normalized} =
        :timer.tc(fn -> Orbital.Activity.Timeline.Normalize.normalize_activities(plan) end)

      {pin_us, revision} =
        :timer.tc(fn ->
          Orbital.Timeline.Transitions.RevisionReplay.normalized_revision_id(normalized)
        end)

      IO.inspect({normalize_us, pin_us}, label: "setup normalization and pin us")

      if parity?, do: IO.puts("normalized #{Corpus.digest(normalized)}")
      manifest = Corpus.manifest(plan, revision)
      data = Corpus.delivery(count, revision, mode, rich?)

      data
      |> Stream.map(&[JSON.encode_to_iodata!(&1), "\n"])
      |> Stream.into(File.stream!(file))
      |> Stream.run()

      input = if mode == "list", do: Enum.to_list(data)
      input = if opts[:malformed], do: Corpus.malformed(input), else: input

      {initial, sink} =
        cond do
          parity? ->
            {Corpus.start(), &Corpus.add/2}

          mode == "serialize" ->
            {0,
             fn row, n ->
               Orbital.Artifact.Encoding.content_digest(row)
               n + 1
             end}

          true ->
            {0, fn _, n -> n + 1 end}
        end

      # The catalogue is cached per VM. Keep first-use startup separate from delivery work.
      unless mode in ["list", "validate", "decode"] do
        {cold_us, {:ok, _, _}} =
          :timer.tc(fn -> Orbital.Artifact.Catalog.fetch("scheduler_handoff_manifest.v2") end)

        IO.inspect(cold_us, label: "catalogue lookup us")
      end

      :erlang.garbage_collect()

      IO.inspect({mode, count, size, File.stat!(file).size, :erlang.memory(:total)},
        label: "mode, rows, plan, bytes, initial VM"
      )

      sample(:start)
      send(monitor, :measuring)
      started = System.monotonic_time(:microsecond)

      {us, report} =
        :timer.tc(fn ->
          case mode do
            "list" ->
              Feedback.reconciliation(plan, input)

            check when check in ["decode", "validate"] ->
              File.stream!(file)
              |> Enum.each(fn line ->
                row = JSON.decode!(line)
                if check == "validate", do: [] = RealizedActivitySpec.issues(row)
                :crypto.hash(:sha256, line)
              end)

              %{}

            _ ->
              {:ok, summary, emitted} =
                FeedbackInput.reduce(
                  plan,
                  manifest,
                  fn ->
                    sample(:reopen)

                    IO.inspect(System.monotonic_time(:microsecond) - started,
                      label: "pass start us"
                    )

                    File.stream!(file, 65536)
                  end,
                  initial,
                  sink
                )

              if parity? do
                IO.puts("bulk #{Corpus.finish(Corpus.add(summary, emitted))}")
              else
                ^emitted = summary["row_count"]
              end

              summary
          end
        end)

      if parity? && mode == "list", do: IO.puts("list #{Corpus.report(report)}")
      sample(:finish)

      IO.inspect(
        {us, us / count, report["status_counts"],
         :erts_debug.flat_size(Map.delete(report, "rows")) * 8},
        label: "us, us/row, status, summary bytes"
      )
    after
      File.rm(file)
    end
  end

  def monitor(pid, ref, p, v, start) do
    receive do
      :measuring -> monitor(pid, ref, 0, 0, start)
      {:DOWN, ^ref, _, _, why} -> IO.inspect({why, p, v}, label: "exit, peak worker and VM bytes")
    after
      20 ->
        m =
          case Process.info(pid, :memory) do
            {:memory, x} -> x
            _ -> 0
          end

        vm = :erlang.memory(:total)

        if vm > 6_000_000_000 or System.monotonic_time(:second) - start > 600,
          do: Process.exit(pid, :kill)

        monitor(pid, ref, max(p, m), max(v, vm), start)
    end
  end
end

parent = self()
{pid, ref} = spawn_monitor(fn -> FeedbackBench.run(System.argv(), parent) end)
FeedbackBench.monitor(pid, ref, 0, 0, System.monotonic_time(:second))
