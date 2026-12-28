defmodule Orbital.Workspace.TestRunnerTest do
  use ExUnit.Case, async: true
  @moduletag :tmp_dir

  alias Mix.Tasks.Orbital.Test, as: TestTask
  alias Orbital.Workspace.TestRunner

  defp entries(names), do: for(name <- names, do: %{name: name, dir: "/nowhere"})

  defp run(names, runner, opts) do
    {:ok, lines} = Agent.start_link(fn -> [] end)
    emit = fn line -> Agent.update(lines, &[line | &1]) end

    results =
      TestRunner.run(entries(names), [runner: runner, emit: emit] ++ opts)

    {results, lines |> Agent.get(& &1) |> Enum.reverse()}
  end

  test "runs every entry with the pass-through args and reports failures", %{tmp_dir: dir} do
    runner = fn entry, args, log ->
      File.write!(log, "output of #{entry.name} #{inspect(args)}\nboom\n")
      if entry.name == :b, do: 2, else: 0
    end

    {results, lines} = run([:a, :b, :c], runner, args: ["--failed"], log_dir: dir)

    assert results |> Enum.map(& &1.name) |> Enum.sort() == [:a, :b, :c]
    assert Enum.find(results, &(&1.name == :b)).status == 2
    assert Enum.any?(lines, &(&1 =~ ~r/\[\d\/3\] FAIL  b /))
    assert Enum.any?(lines, &(&1 =~ ~r/\[\d\/3\] PASS  a /))
    assert Enum.any?(lines, &(&1 =~ "output of b [\"--failed\"]"))
  end

  test "never exceeds the job limit", %{tmp_dir: dir} do
    {:ok, counter} = Agent.start_link(fn -> {0, 0} end)

    runner = fn _entry, _args, _log ->
      Agent.update(counter, fn {now, max} -> {now + 1, max(max, now + 1)} end)
      Process.sleep(30)
      Agent.update(counter, fn {now, max} -> {now - 1, max} end)
      0
    end

    run([:a, :b, :c, :d, :e], runner, jobs: 2, log_dir: dir)
    assert {0, 2} = Agent.get(counter, & &1)
  end

  test "summary table lists every entry and the verdict", %{tmp_dir: dir} do
    runner = fn entry, _args, _log -> if entry.name == :b, do: 1, else: 0 end
    {results, _} = run([:a, :b], runner, log_dir: dir)

    pass = TestRunner.summary(entries([:a]), Enum.filter(results, &(&1.name == :a)))
    assert pass =~ "TESTS PASS: 1 project(s)"

    fail = TestRunner.summary(entries([:a, :b, :c]), results)
    assert fail =~ "b  FAIL"
    assert fail =~ "c  NOT RUN"
    assert fail =~ "TESTS FAIL: b"
  end

  test "the failure tail keeps the end of the log", %{tmp_dir: dir} do
    log = Path.join(dir, "x.log")
    File.write!(log, Enum.map_join(1..200, "\n", &"line #{&1}"))
    tail = TestRunner.failure_tail(%{name: :x, log: log})
    assert tail =~ "line 200"
    refute tail =~ "line 100\n"
  end

  test "shows earlier failures once and retains the final failure and summary", %{tmp_dir: dir} do
    log = Path.join(dir, "failures.log")

    File.write!(log, [
      "  1) test first (Example)\n     test/a.exs:1\n     stacktrace:\n       first_frame\n",
      "  2) test second (Example)\n     test/b.exs:2\n     second_error\n",
      String.duplicate("       deep_frame\n", 120),
      "  3) test third (Example)\n     test/c.exs:3\n     third_error\n",
      "Result: 7/10 passed\nFailed: 3 tests\n"
    ])

    output = TestRunner.failure_tail(%{name: :example, log: log})

    for name <- ~w(first second third) do
      assert length(String.split(output, "test #{name} (Example)")) == 2
    end

    assert output =~ "first_frame"
    assert output =~ "second_error"
    assert output =~ "third_error"
    assert output =~ "excerpt truncated"
    assert output =~ "Result: 7/10 passed\nFailed: 3 tests"
  end

  test "keeps a module setup failure before the log tail", %{tmp_dir: dir} do
    log = Path.join(dir, "setup.log")

    header =
      "  1) Example.FleetTest: failure on setup_all callback, all tests have been invalidated"

    File.write!(log, [
      header,
      "\n     ** (RuntimeError) fixture failed\n",
      String.duplicate("       stack frame\n", 80),
      "Result: 5 invalid\n"
    ])

    output = TestRunner.failure_tail(%{name: :example, log: log})
    assert output =~ header
    assert output =~ "fixture failed"
    assert output =~ "Result: 5 invalid"
  end

  test "bounds the number of excerpts and oversized lines", %{tmp_dir: dir} do
    log = Path.join(dir, "many.log")
    failures = for i <- 1..20, do: "  #{i}) test case #{i} (Example)\n"

    File.write!(log, [
      failures,
      String.duplicate("line\n", 70),
      String.duplicate("x", 20_000),
      "\nResult: 0/20 passed"
    ])

    output = TestRunner.failure_tail(%{name: :example, log: log})
    assert output =~ "16) test case 16"
    refute output =~ "17) test case 17"
    assert output =~ "4 more failure(s)"
    refute output =~ String.duplicate("x", 1025)
    assert output =~ "Result: 0/20 passed"
  end

  test "runs a real mix test in a project directory", %{tmp_dir: dir} do
    project = Path.join(dir, "proj")
    File.mkdir_p!(Path.join(project, "test"))

    File.write!(Path.join(project, "mix.exs"), """
    defmodule Proj.MixProject do
      use Mix.Project
      def project, do: [app: :proj, version: "0.1.0", deps: []]
    end
    """)

    File.write!(Path.join(project, "test/test_helper.exs"), "ExUnit.start()\n")

    File.write!(Path.join(project, "test/a_test.exs"), """
    defmodule ATest do
      use ExUnit.Case
      test "ok", do: assert true
      test "bad", do: assert Enum.member?(System.argv(), "never")
    end
    """)

    log = Path.join(dir, "proj.log")
    assert TestRunner.run_test(%{dir: project}, ["--exclude", "test"], log) == 0
    assert TestRunner.run_test(%{dir: project}, [], log) == 2
    assert File.read!(log) =~ "Failed: 1 test"
  end

  test "the task splits arguments after --" do
    assert TestTask.split_pass_through(["--dry-run", "--", "--failed", "--seed", "0"]) ==
             {["--dry-run"], ["--failed", "--seed", "0"]}

    assert TestTask.split_pass_through(["a"]) == {["a"], []}
  end
end
