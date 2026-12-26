# From orbital_campaign: mix run ../orbital_bench/dev/feedback.exs bulk 100000 [plan_count]
# Use list, validate, decode or duplicates for the other workloads.
defmodule FeedbackBench do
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
    size = String.to_integer(List.first(rest, n))
    file = Path.join(System.tmp_dir!(), "feedback-#{System.pid()}.jsonl")

    try do
      plan =
        for i <- 1..size,
            do: %{
              "id" => "a#{i}",
              "type" => "observe",
              "target_id" => "t#{rem(i, 100)}",
              "starts_at_s" => i * 10,
              "ends_at_s" => i * 10 + 5
            }

      {normalize_us, normalized} =
        :timer.tc(fn -> Orbital.Activity.Timeline.Normalize.normalize_activities(plan) end)

      {pin_us, revision} =
        :timer.tc(fn ->
          Orbital.Timeline.Transitions.RevisionReplay.normalized_revision_id(normalized)
        end)

      IO.inspect({normalize_us, pin_us}, label: "setup normalization and pin us")

      manifest =
        Map.put(
          %{
            "schema_contract" => "scheduler_handoff_manifest.v2",
            "manifest_id" => "example",
            "rows" => Enum.map(plan, &%{"id" => &1["id"], "activity_id" => &1["id"]})
          },
          "plan_revision",
          revision
        )

      data =
        Stream.map(1..count, fn i ->
          key = if mode == "duplicates", do: rem(i - 1, div(count, 2)) + 1, else: i

          %{
            "schema_contract" => "realized_activity.v2",
            "manifest_id" => "example",
            "handoff_row_id" => "a#{key}",
            "plan_revision" => manifest["plan_revision"],
            "id" => "r#{i}",
            "planned_activity_id" => "a#{key}",
            "status" => "completed",
            "actual_starts_at_s" => i * 10 + 1,
            "actual_ends_at_s" => i * 10 + 6,
            "actual_data_volume_mb" => 1.0
          }
        end)

      data
      |> Stream.map(&[JSON.encode_to_iodata!(&1), "\n"])
      |> Stream.into(File.stream!(file))
      |> Stream.run()

      input = if mode == "list", do: Enum.to_list(data)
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
                  0,
                  fn _, n ->
                    n + 1
                  end
                )

              ^emitted = summary["row_count"]
              summary
          end
        end)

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
