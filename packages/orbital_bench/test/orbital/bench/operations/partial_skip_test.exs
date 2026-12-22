defmodule Orbital.Bench.Operations.PartialSkipTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionReference.{ReferenceMission, Operations.Scenario}
  alias Orbital.MissionVerification.PlanValidation.{Operations, Commands}
  alias Orbital.MissionReference.IndependentPlanFixture, as: F
  alias Orbital.MissionAnalysis.Scheduling.CommandDelivery
  @moduletag timeout: 120_000

  defp load(name),
    do:
      ReferenceMission.load!(
        Application.app_dir(:orbital_mission_reference, "priv/studies/#{name}.json")
      )

  defp run(m, s, script) do
    Process.put(:skip_files, %{})

    report =
      Scenario.run!(m, s, script, fn k, v ->
        Process.put(:skip_files, Map.put(Process.get(:skip_files), k, v))
      end)

    files = Process.delete(:skip_files)
    assert report["verification_status"] == "passed"
    result = Operations.validate(report, F.load(files))
    assert result["status"] == "passed", inspect(result["issues"])
    {report, files}
  end

  defp rejects(report, files, code) do
    result = Operations.validate(report, F.load(files))
    assert Enum.any?(result["issues"], &(&1["code"] == code)), inspect(result["issues"])
  end

  test "a skipped destination preserves the brake committed before an intervening hold" do
    script = load("partial_skip_operations")
    [_, step] = script["steps"]

    steps = [
      %{step | "id" => "braking", "as_of_s" => 820_497_681, "not_executed_request_ids" => []},
      %{
        step
        | "id" => "recover",
          "as_of_s" => 820_498_150,
          "not_executed_request_ids" => ["late-1"]
      }
    ]

    {report, files} =
      run(load("rolling_state_reference"), load("rolling_state_planning"), %{
        script
        | "steps" => steps
      })

    path = ~w(payload inputs study saved_motion assets demo-3 committed)
    prefix = get_in(files["step-01-revised_snapshot.json"], path)
    assert %{"starts_at_s" => 820_497_681, "strict" => true} = prefix
    key = "step-02-execution_snapshot.json"
    replay = files[key]
    assert :json.encode(get_in(replay, path)) == :json.encode(prefix)

    [brake | _] =
      get_in(
        replay,
        ~w(payload report attitude_planning horizon_coverage assets demo-3 terminal_motion phases)
      )

    assert brake["kind"] == "brake"
    assert brake["ends_after_s"] == prefix["ends_at_s"] - prefix["starts_at_s"]

    assert brake["source_phase"] === %{
             "source_epoch_s" => prefix["source_plan"]["source_epoch_s"],
             "phase" => hd(prefix["source_plan"]["phases"])
           }

    altered = replay |> put_in(path, :null) |> F.bind()
    rejects(report, Map.put(files, key, altered), "execution_replay_binding")
  end

  test "an unaffected acquisition remains pinned and the validator binds each skip window and terminal" do
    {report, files} =
      run(
        load("operations_loop_reference"),
        load("operations_loop_planning"),
        load("partial_skip_operations")
      )

    row = List.last(report["steps"])

    assert Enum.any?(
             row["accepted_plan"]["activities"],
             &(&1["request_id"] == "late-1" and &1["asset_id"] == "demo-3" and &1["protected"])
           )

    path = [
      "steps",
      Access.at(1),
      "review",
      "execution_update",
      "skip_scope",
      "assets",
      "demo-2",
      "disposition"
    ]

    rejects(put_in(report, path, "follows_saved_parent_motion"), files, "execution_skip_scope")

    key = "step-02-execution_snapshot.json"

    for path <- [
          ~w(saved_motion assets demo-3 terminal strict),
          ~w(horizon terminals demo-2 mode)
        ] do
      altered =
        files[key]
        |> put_in(
          ["payload", "inputs", "study"] ++ path,
          if(List.last(path) == "strict", do: false, else: "reflecting")
        )
        |> F.bind()

      rejects(report, Map.put(files, key, altered), "execution_replay_binding")
    end

    key = "step-02-revised_snapshot.json"

    altered =
      files[key]
      |> update_in(
        ~w(payload inputs study scheduling protected_activities),
        &Enum.reject(&1, fn a -> a["request_id"] == "late-1" end)
      )
      |> F.bind()

    rejects(report, Map.put(files, key, altered), "advance_inputs_or_ledger")
  end

  test "two owners recover separately and a later executed service ends a divergence" do
    script = load("partial_skip_operations")
    [first, step] = script["steps"]

    for {dt, ids, owners} <- [
          {200, ~w(early-2 early-3), ~w(demo-2 demo-3)},
          # Check reconvergence after the second late service has finished.
          {520, ["early-3"], ["demo-3"]},
          {550, ["late-1"], ["demo-3"]}
        ] do
      step = %{step | "as_of_s" => 820_497_600 + dt, "not_executed_request_ids" => ids}

      {r, files} =
        run(load("operations_loop_reference"), load("operations_loop_planning"), %{
          script
          | "steps" => [first, step]
        })

      scope = List.last(r["steps"])["review"]["execution_update"]["skip_scope"]
      assert Enum.sort(Map.keys(scope["assets"])) == owners
      assert scope["requests"] == Map.new(ids, &{&1, "expired"})
      [w] = scope["assets"]["demo-3"]["windows"]
      assert w["starts_at_s"] == if(dt == 550, do: 820_497_680.5, else: 820_497_600)

      motion =
        files["step-02-execution_snapshot.json"]["payload"]["inputs"]["study"]["saved_motion"][
          "assets"
        ]["demo-3"]

      if dt == 520 do
        assert w["reconverges_at_request_id"] == "late-1"
        assert w["ends_at_s"] == 820_497_980.5
        assert motion["acquisitions"] == %{} and motion["terminal"]["strict"]
      else
        assert w["reconverges_at_request_id"] == :null
        assert motion["terminal"] == :null
      end
    end
  end

  test "reopened service moves to another spacecraft and requires its own receipt" do
    m = load("operations_loop_reference")
    s = load("operations_loop_planning")
    script = load("partial_skip_operations")
    [_, step] = script["steps"]

    r =
      List.last(load("automatic_wheel_maintenance")["requests"])
      |> Map.put("ends_at_s", 820_497_950)
      |> Map.put("duration_s", 20)

    m = Map.put(m, "requests", [r])

    m =
      update_in(m, ["assets"], fn assets ->
        Enum.map(
          assets,
          &Map.put(&1, "payloads", %{"fixed_attitude" => %{"activity_types" => ["service"]}})
        )
      end)

    s =
      update_in(s, ["path_constraints", "assets"], fn assets ->
        Map.new(assets, fn {id, a} ->
          {id, Map.put(a, "activity_modes", %{"service" => "reflecting"})}
        end)
      end)

    s =
      update_in(s, ["attitude", "assets"], fn assets ->
        Map.new(assets, fn {id, a} ->
          {id, Map.put(a, "pointing_configurations", %{"fixed_attitude" => %{}})}
        end)
      end)

    s =
      update_in(s, ["path_constraints", "assets"], fn assets ->
        Map.new(assets, fn {id, a} ->
          {id,
           put_in(Map.put(a, "rules", []), ["modes", "reflecting", "optical_behavior"], "stowed")}
        end)
      end)

    c = load("command_delivery_planning")["scheduling"]["command_delivery"]
    [cmd] = c["contacts"]

    b =
      Map.merge(cmd, %{
        "id" => "second",
        "scenario_id" => "demo-1",
        "starts_at_s" => 820_497_710,
        "ends_at_s" => 820_497_715
      })

    c = %{
      c
      | "contacts" => [cmd, b],
        "requirements" => [
          Map.merge(hd(c["requirements"]), %{
            "deadline_s" => 820_497_900,
            "contact_ids" => ["service_command", "second"],
            "lead_time_s" => 30
          })
        ]
    }

    s = put_in(s, ["scheduling", "command_delivery"], c)

    steps = [
      %{
        step
        | "as_of_s" => 820_497_706,
          "not_executed_request_ids" => ["service"],
          "energy_losses_wh" => %{"demo-3" => %{"battery" => 7.5}}
      },
      %{step | "id" => "later", "as_of_s" => 820_497_720, "not_executed_request_ids" => []}
    ]

    {report, files} = run(m, s, %{script | "steps" => steps})
    [first, last] = report["steps"]

    assert first["review"]["execution_update"]["skip_scope"]["requests"] == %{
             "service" => "reopened"
           }

    assert [%{"asset_id" => "demo-1", "request_id" => "service"}] =
             last["accepted_plan"]["activities"]

    update = last["state_update"]

    assert [%{"asset_id" => "demo-1"} = new, %{"asset_id" => "demo-3"} = original] =
             update["command_receipts"]

    assert first["state_update"]["command_receipts"] == [original]

    assert_raise ArgumentError, ~r/duplicate command receipt/, fn ->
      CommandDelivery.validate!(%{c | "receipts" => [new, new]})
    end

    mismatch = put_in(update, ["command_receipts", Access.at(0), "asset_id"], "demo-3")

    assert [%{"code" => "synthetic_command_receipts"}] =
             Commands.receipts(files["step-01-revised_snapshot.json"], mismatch, "second")
  end
end
