defmodule Orbital.Campaign.CandidateRefresh.OrientationTest do
  use ExUnit.Case, async: false

  alias Orbital.Artifact.{Catalog, Encoding}
  alias Orbital.Astro.EarthOrientation.{CIPTable, Finals2000A}
  alias Orbital.Campaign.CandidateRefresh
  alias CandidateRefresh.ExecutionPolicy
  alias Orbital.Campaign.Validation.Level5ContractFixtures, as: Fixtures
  alias Orbital.Foundation.Epoch

  @generated ~U[2026-05-14 00:00:00Z]
  @source ~w(environment earth_orientation eop_source)
  defp state_path, do: ["accepted_planning_state", "spacecraft_states", Access.at(0)]

  defp run(input), do: CandidateRefresh.run(input, generated_at: @generated)

  defp policy(artifact),
    do: get_in(artifact, ~w(assumptions model_assumptions candidate_refresh_execution_policy))

  defp pin(bytes), do: %{"bytes" => bytes, "sha256" => Encoding.sha256_hex(bytes)}

  defp request(t, duration, eop) do
    Fixtures.candidate_refresh_request()
    |> Map.put("eop", eop)
    |> Map.put("current_epoch_s", t)
    |> put_in(state_path() ++ ~w(epoch seconds), trunc(t))
    |> put_in(~w(remaining_horizon starts_at_s), t)
    |> put_in(~w(remaining_horizon ends_at_s), t + duration)
  end

  defp daily do
    Application.app_dir(:orbital_astro, "priv/reference_data/finals2000A.daily") |> File.read!()
  end

  defp source(bytes) do
    Map.merge(pin(bytes), %{"format" => "finals2000a", "column_set" => "bulletin_a"})
  end

  defp failure(request) do
    assert {:error, {:candidate_refresh_execution_failed, :validate_input, reason}} = run(request)
    reason
  end

  test "a captured publication governs expiry and is reverified offline" do
    bytes = File.read!("../orbital_foundation/test/support/Leap_Second.dat")
    records = File.read!("../orbital_astro/test/fixtures/earth_orientation/expiry.txt")

    first =
      records |> String.split("\n") |> hd() |> String.replace("27 628 61584", "27 627 61583")

    eop = source(first <> "\n" <> records) |> Map.put("predicted", "allow")
    t = (61584 - 51544) * 86400.0

    leap =
      String.replace(bytes, "28 June 2027", "1 January 2028")
      |> pin()
      |> Map.put("format", "leap_second_dat")

    input = request(t, 600, Map.put(eop, "leap_seconds", leap))
    assert {:ok, artifact} = run(input)
    assert get_in(policy(artifact), @source ++ ["leap_table_sha256"]) == leap["sha256"]

    assert {:earth_orientation, :source_digest_mismatch} =
             failure(put_in(input, ~w(eop leap_seconds bytes), bytes))

    assert {:earth_orientation, :expired_leap_table} =
             failure(put_in(input, ~w(eop leap_seconds), Map.merge(leap, pin(bytes))))
  end

  test "physical orientation removes the zero-phase pass at Greenwich" do
    assert {:ok, artifact} =
             Fixtures.candidate_refresh_request()
             |> put_in(~w(ground_station longitude_deg), 0.0)
             |> run()

    assert artifact["refreshed_windows"]["access_windows"] == []
    assert artifact["candidate_activities"] == []
  end

  test "independent one-second PyERFA scan finds exactly the production windows" do
    for c <- File.read!("test/fixtures/orientation/access.json") |> JSON.decode!() do
      t = c["epoch_s"]
      duration = c["duration_s"]

      eop =
        if t == 0 do
          Fixtures.eop()
        else
          {:ok, bytes} = Finals2000A.excerpt(daily(), Epoch.new!(t), Epoch.new!(t + duration))
          Map.merge(Fixtures.eop(), pin(bytes))
        end

      input =
        request(t, duration, eop)
        |> put_in(state_path() ++ ~w(state_vector velocity_km_s), c["velocity"])
        |> put_in(~w(ground_station latitude_deg), c["latitude"])
        |> put_in(~w(ground_station longitude_deg), c["longitude"])

      assert {:ok, artifact} = run(input)
      assert [window] = artifact["refreshed_windows"]["access_windows"]
      [aos, los] = c["physical_s"]
      assert_in_delta window["starts_at_s"] - t, aos, 0.0001
      assert_in_delta window["ends_at_s"] - t, los, 0.0001
    end
  end

  test "captured source is byte-exact, replayable and independently bound to windows" do
    input = Fixtures.candidate_refresh_request()
    assert {:ok, artifact} = run(input)
    doc = policy(artifact)
    eop = doc["eop"]
    src = get_in(doc, @source)
    assert src["sha256"] == Encoding.sha256_hex(eop["bytes"])
    assert src["byte_count"] == byte_size(eop["bytes"])
    assert src["consumer"] == "earth_orientation"
    assert src["column_set"] == "bulletin_b"
    assert src["predicted"] == "reject"
    assert src["leap_table_sha256"] == Orbital.Foundation.LeapSeconds.dataset().sha256

    refute String.contains?(
             :json.encode(artifact["candidate_refresh_execution"]) |> IO.iodata_to_binary(),
             "51544.00 I"
           )

    replay =
      Map.drop(input, ~w(eop spacecraft ground_station)) |> Map.put("execution_policy", doc)

    assert {:ok, ^artifact} = run(replay)

    for {path, value} <- [
          {~w(eop bytes), eop["bytes"] <> "\n"},
          {~w(eop sha256), String.duplicate("0", 64)},
          {@source ++ ["sha256"], String.duplicate("1", 64)},
          {@source ++ ["byte_count"], 1},
          {@source ++ ["byte_count"], src["byte_count"] * 1.0},
          {~w(environment earth_orientation cip_step_s), 3600}
        ] do
      bad = put_in(doc, path, value)
      assert {:error, _} = ExecutionPolicy.validate_serialized(bad)

      assert {:error, _} =
               ExecutionPolicy.validate_serialized(
                 Map.put(bad, "policy_fingerprint", ExecutionPolicy.fingerprint(bad))
               )
    end

    assert {:ok, other} = run(Map.put(input, "eop", Map.merge(eop, pin(eop["bytes"] <> "\n"))))
    refute other["refresh_id"] == artifact["refresh_id"]
    refute policy(other)["policy_fingerprint"] == doc["policy_fingerprint"]
    assert {:error, _} = Catalog.validate(Map.put(other, "refresh_id", artifact["refresh_id"]))

    assert {:error, _} =
             Catalog.validate(
               put_in(
                 artifact,
                 ~w(candidate_refresh_execution policies) ++ @source ++ ["sha256"],
                 "changed"
               )
             )
  end

  test "capture rejects missing, oversized, non-ASCII, unpinned and ambiguous data" do
    input = Fixtures.candidate_refresh_request()
    assert {:missing_input, "eop"} = failure(Map.delete(input, "eop"))

    for extra <- [
          %{"path" => "local"},
          pin(String.duplicate(" ", 65_537)),
          pin("é" <> Fixtures.eop()["bytes"]),
          %{"predicted" => "maybe"},
          %{"column_set" => "c04"},
          %{"as_of" => "2026-01-02"},
          %{"max_age_days" => 2},
          %{"sha256" => "wrong"}
        ] do
      assert {:earth_orientation, _} = failure(Map.update!(input, "eop", &Map.merge(&1, extra)))
    end

    assert {:earth_orientation, _} = failure(update_in(input, ["eop"], &Map.delete(&1, "sha256")))

    for start <- [-2.0 * 86400, 2.0 * 86400] do
      assert {:earth_orientation, {:outside_coverage, :earth_orientation, _}} =
               failure(request(start, 86400, Fixtures.eop()))
    end

    assert {:error, :missing_interpolation_support} =
             Finals2000A.excerpt(Fixtures.eop()["bytes"], Epoch.new!(-86400), Epoch.new!(600))
  end

  test "preflight checks predicted interpolation support, absent offsets, snapshot age and leap expiry" do
    t = (61368 - 51544) * 86400.0
    input = request(t, 600, source(daily()))
    assert {:earth_orientation, :observed_eop_required} = failure(input)

    eop =
      Map.merge(input["eop"], %{
        "predicted" => "allow",
        "retrieved_on" => "2026-12-09",
        "as_of" => "2026-12-12",
        "max_age_days" => 3
      })

    assert {:ok, artifact} = run(Map.put(input, "eop", eop))
    src = get_in(policy(artifact), @source)

    assert src["bracket_node_status_counts"]["celestial_pole"] == %{
             "observed" => 1,
             "predicted" => 1
           }

    assert src["as_of"] == "2026-12-12"

    assert {:earth_orientation, {:stale_earth_orientation, 3}} =
             failure(request(t, 600, Map.put(eop, "max_age_days", 2)))

    bytes =
      Fixtures.eop()["bytes"]
      |> String.split("\n", trim: true)
      |> Enum.map_join("\n", &binary_part(&1, 0, 165))

    assert {:earth_orientation, :observed_eop_required} =
             failure(request(0.0, 600, Map.merge(Fixtures.eop(), pin(bytes))))

    expired =
      File.read!("../orbital_astro/test/fixtures/earth_orientation/expiry.txt")
      |> source()
      |> Map.put("predicted", "allow")

    assert {:earth_orientation, :expired_leap_table} =
             failure(request((61584 - 51544) * 86400.0, 600, expired))
  end

  test "drag consumes only the independent rate while access consumes the selected EOP" do
    base = Fixtures.candidate_refresh_request()
    {a, ta} = traced_run(base)
    {b, tb} = traced_run(put_in(base, ~w(eop column_set), "bulletin_a"))
    {c, tc} = traced_run(Map.put(base, "co_rotation_rate_rad_s", 0.0))

    assert ta.states === tb.states
    refute ta.states === tc.states
    assert ta.assumptions.atmosphere_co_rotation["rate_rad_s"] == 7.2921150e-5
    assert tc.assumptions.atmosphere_co_rotation["rate_rad_s"] == 0.0
    refute Map.has_key?(tc.assumptions, :earth_rotation_provider)
    refute get_in(policy(a), @source) == get_in(policy(b), @source)
    assert get_in(policy(a), @source) == get_in(policy(c), @source)
    assert {:error, _} = run(Map.put(base, "co_rotation_rate_rad_s", 0.01))
  end

  defp traced_run(input) do
    module = Orbital.Astro.Propagators.J2Drag
    Code.ensure_loaded!(module)
    target = {module, :propagate_captured, 3}
    assert :erlang.trace_pattern(target, [{:_, [], [{:return_trace}]}], []) == 1

    try do
      task =
        Task.async(fn ->
          receive do
            :start -> run(input)
          end
        end)

      pid = task.pid
      :erlang.trace(pid, true, [:call])
      send(pid, :start)
      assert {:ok, artifact} = Task.await(task)
      assert_receive {:trace, ^pid, :return_from, ^target, {:ok, trajectory}}, 1000
      {artifact, trajectory}
    after
      :erlang.trace_pattern(target, false, [])
    end
  end

  test "the source must include both outer interpolation nodes" do
    rows = String.split(Fixtures.eop()["bytes"], "\n", trim: true)

    for subset <- [tl(rows), Enum.take(rows, 3)] do
      eop = Map.merge(Fixtures.eop(), pin(Enum.join(subset, "\n")))

      assert {:earth_orientation, :missing_interpolation_support} =
               failure(request(0.0, 600, eop))
    end
  end

  test "C04 observed daily data uses the same physical execution path" do
    eop =
      File.read!("../orbital_astro/test/fixtures/earth_orientation/c04.txt")
      |> pin()
      |> Map.merge(%{"format" => "eop_c04", "column_set" => "c04"})

    assert {:ok, result} = run(request((57753 - 51544) * 86400.0, 600, eop))
    assert get_in(policy(result), @source ++ ["column_set"]) == "c04"
  end

  test "execution parses once and builds one CIP table, independent replay only reparses" do
    parser = {Orbital.Astro.EarthOrientation.Series, :parse, 2}
    Code.ensure_loaded!(elem(parser, 0))
    target = {CIPTable, :build, 3}
    Code.ensure_loaded!(CIPTable)
    assert :erlang.trace_pattern(target, true, [:call_count]) == 1
    assert :erlang.trace_pattern(parser, true, [:call_count]) == 1

    try do
      assert {:ok, artifact} = run(Fixtures.candidate_refresh_request())
      assert {:call_count, 1} = :erlang.trace_info(parser, :call_count)
      assert :ok = ExecutionPolicy.validate_serialized(policy(artifact))
      assert {:ok, _} = Catalog.validate(artifact)
      assert {:call_count, 3} = :erlang.trace_info(parser, :call_count)
      assert {:call_count, 1} = :erlang.trace_info(target, :call_count)
    after
      :erlang.trace_pattern(parser, false, [:call_count])
      :erlang.trace_pattern(target, false, [:call_count])
    end
  end
end
