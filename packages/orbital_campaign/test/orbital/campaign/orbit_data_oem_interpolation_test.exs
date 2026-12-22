defmodule Orbital.Campaign.OrbitDataOemInterpolationTest do
  use ExUnit.Case, async: true

  alias Orbital.Campaign.CandidateRefresh.FreshnessReport
  alias Orbital.Foundation.Epoch
  alias Orbital.OrbitData

  @revision "linear-oem-fixture.v1"

  test "interpolates analytical linear motion with bounded cubic Hermite evidence" do
    kvn = linear_oem()

    assert {:ok, artifact} =
             OrbitData.import_ccsds_oem(kvn,
               interpolate: true,
               strategy_epoch: Epoch.new!(90.0, :utc),
               source_revision: @revision,
               max_bracket_s: 60.0
             )

    assert artifact["snapshot_id"] == "ccsds_oem:LINEAR-1:2000-01-01T12:01:30.000000Z"
    assert [state] = artifact["spacecraft_states"]
    assert state["epoch"] == %{"seconds" => 90, "femtoseconds" => 0, "scale" => "utc"}
    assert state["state_vector"]["position_km"] == [7090.0, 180.0, 270.0]
    assert state["state_vector"]["velocity_km_s"] == [1.0, 2.0, 3.0]
    assert state["quality"]["covariance_status"] == "not_present"

    evidence = artifact["provenance"]["oem_interpolation"]
    assert evidence["id"] =~ ~r/^oem_interpolation:sha256:[0-9a-f]{64}$/

    assert evidence["requested_epoch"] == %{
             "seconds" => 90,
             "femtoseconds" => 0,
             "scale" => "utc"
           }

    assert evidence["interpolation"] == %{
             "fraction" => 0.5,
             "method" => "cubic_hermite_position_velocity",
             "selection" => "interpolated",
             "source_declared_degree" => "3",
             "source_declared_method" => "HERMITE",
             "version" => "1"
           }

    assert %{
             "before" => %{
               "sample_index" => 1,
               "epoch" => "2000-01-01T12:01:00.000",
               "instant" => %{"seconds" => 60, "femtoseconds" => 0, "scale" => "utc"},
               "position_km" => [7060.0, 120.0, 180.0],
               "velocity_km_s" => [1.0, 2.0, 3.0]
             },
             "after" => %{
               "sample_index" => 2,
               "epoch" => "2000-01-01T12:02:00.000",
               "instant" => %{"seconds" => 120, "femtoseconds" => 0, "scale" => "utc"},
               "position_km" => [7120.0, 240.0, 360.0],
               "velocity_km_s" => [1.0, 2.0, 3.0]
             },
             "span_s" => 60.0,
             "max_bracket_s" => 60.0,
             "bounded" => true
           } = evidence["source_bracket"]

    assert evidence["coverage"] == %{
             "declared_start_epoch" => "2000-01-01T12:00:00.000",
             "declared_stop_epoch" => "2000-01-01T12:02:00.000",
             "declared_starts_at_s" => 0.0,
             "declared_ends_at_s" => 120.0,
             "effective_start_epoch" => "2000-01-01T12:00:10.000",
             "effective_stop_epoch" => "2000-01-01T12:01:50.000",
             "effective_starts_at_s" => 10.0,
             "effective_ends_at_s" => 110.0,
             "policy" => "OEM_USEABLE_START_TIME_USEABLE_STOP_TIME"
           }

    assert evidence["object"] == %{
             "object_name" => "LINEAR",
             "object_id" => "LINEAR-1",
             "center_name" => "EARTH"
           }

    assert evidence["frame"] == %{
             "source_ref_frame" => "EME2000",
             "accepted_state_frame" => "earth_inertial_j2000",
             "conversion_applied" => false
           }

    assert evidence["time"] == %{
             "source_time_system" => "UTC",
             "requested_time_scale" => "utc",
             "conversion_applied" => false
           }

    assert evidence["source"]["source_revision"] == @revision
    assert evidence["source"]["source_id"] == state["source"]["source_id"]
    assert evidence["source"]["content_identity"]["sha256"] == sha256(kvn)
    assert artifact["source"]["source_revision"] == @revision

    assert evidence["covariance"] == %{
             "present" => false,
             "matrix_present" => false,
             "status" => "not_present"
           }

    assert evidence["assumptions"] != []
    assert evidence["known_limits"] != []
    assert state["metadata"]["oem_interpolation_evidence_id"] == evidence["id"]
    assert state["metadata"]["interpolation_method"] == "cubic_hermite_position_velocity"
    assert state["metadata"]["interpolation_version"] == "1"

    assert {:ok, %{"schema_contract" => "accepted_planning_state.v1"}} =
             Orbital.Artifact.Catalog.validate(artifact,
               schema_contract: "accepted_planning_state.v1"
             )
  end

  test "selects the exact source sample at an exact strategy epoch" do
    assert {:ok, artifact} = interpolate(linear_oem(), 60.0, max_bracket_s: 1.0)
    assert [state] = artifact["spacecraft_states"]
    assert state["state_vector"]["position_km"] == [7060.0, 120.0, 180.0]
    assert state["state_vector"]["velocity_km_s"] == [1.0, 2.0, 3.0]

    evidence = artifact["provenance"]["oem_interpolation"]
    assert evidence["interpolation"]["method"] == "exact_sample"
    assert evidence["interpolation"]["selection"] == "exact_sample"
    assert evidence["source_bracket"]["before"] == evidence["source_bracket"]["after"]
    assert evidence["source_bracket"]["before"]["sample_index"] == 1
    assert evidence["source_bracket"]["span_s"] == 0.0
    assert artifact["provenance"]["sample_index"] == 1
    assert artifact["provenance"]["sample_epoch"] == "2000-01-01T12:01:00.000"
    assert state["metadata"]["sample_epoch"] == "2000-01-01T12:01:00.000"
  end

  test "enforces declared and usable coverage, source bracketing, and max bracket" do
    assert {:error, {:out_of_coverage, :strategy_epoch}} = interpolate(linear_oem(), 5.0)
    assert {:error, {:out_of_coverage, :strategy_epoch}} = interpolate(linear_oem(), 115.0)

    assert {:error, {:out_of_coverage, :ephemeris_sample_bracket}} =
             linear_oem(
               stop_time: "2000-01-01T12:03:00.000",
               usable_start_time: nil,
               usable_stop_time: nil
             )
             |> interpolate(150.0)

    assert {:error, {:max_bracket_exceeded, 60.0, 30.0}} =
             interpolate(linear_oem(), 90.0, max_bracket_s: 30.0)

    assert {:error, %Orbital.Ccsds.ParseError{reason: :empty_value, keyword: "START_TIME"}} =
             linear_oem(start_time: nil)
             |> interpolate(90.0)
  end

  test "requires explicit strategy epoch and source revision on the opt-in path" do
    assert {:error, {:missing_option, :strategy_epoch}} =
             OrbitData.import_ccsds_oem(linear_oem(),
               interpolate: true,
               source_revision: @revision
             )

    assert {:error, {:missing_option, :source_revision}} =
             OrbitData.import_ccsds_oem(linear_oem(),
               interpolate: true,
               strategy_epoch: Epoch.new!(90.0, :utc)
             )

    assert {:error, {:invalid_option, :source_revision}} =
             OrbitData.import_ccsds_oem(linear_oem(),
               interpolate: true,
               strategy_epoch: Epoch.new!(90.0, :utc),
               source_revision: " "
             )

    assert {:error, {:time_scale_mismatch, "tai", "utc"}} =
             OrbitData.import_ccsds_oem(linear_oem(),
               interpolate: true,
               strategy_epoch: Epoch.new!(90.0, :tai),
               source_revision: @revision
             )

    assert {:error, {:time_scale_mismatch, "tai", "utc"}} =
             OrbitData.import_ccsds_oem(linear_oem() <> covariance_block(),
               interpolate: true,
               strategy_epoch: Epoch.new!(60.0, :tai),
               source_revision: @revision
             )
  end

  test "requires a valid creation date when interpolation has no explicit accepted time" do
    assert {:error, %Orbital.Ccsds.ParseError{reason: :missing_keyword, keyword: "CREATION_DATE"}} =
             linear_oem(creation_date: nil)
             |> interpolate(90.0)

    assert {:error, %Orbital.Ccsds.ParseError{reason: :invalid_epoch, keyword: "CREATION_DATE"}} =
             linear_oem(creation_date: "not-a-date")
             |> interpolate(90.0)
  end

  test "accepts an explicit valid accepted time and downstream freshness has a known age" do
    assert {:ok, artifact} =
             linear_oem(creation_date: "2026-08-19T00:00:00Z")
             |> interpolate(90.0, accepted_at: "2026-08-20T00:00:00Z")

    assert artifact["accepted_at"] == "2026-08-20T00:00:00Z"
    refute artifact["accepted_at"] == "90.0 seconds_since_j2000 UTC"

    freshness =
      FreshnessReport.build(%{
        accepted_state: artifact,
        current_epoch_s: 90.0,
        generated_at: ~U[2026-08-20 00:01:00Z],
        horizon: %{"starts_at_s" => 90.0},
        model_limits: %{},
        refresh: %{}
      })

    assert freshness["accepted_snapshot_age_s"] == 60.0
    assert freshness["status"] == "current"
    assert freshness["unknown_reasons"] == []

    assert {:error, {:invalid_option, :accepted_at}} =
             interpolate(linear_oem(), 90.0, accepted_at: "not-a-date")
  end

  test "uses endpoint velocities for nonlinear asymmetric Hermite motion" do
    kvn =
      linear_oem(
        stop_time: "2000-01-01T12:01:00.000",
        usable_start_time: nil,
        usable_stop_time: nil,
        sample_lines: [
          "2000-01-01T12:00:00.000 0 0 0 0 0 0",
          "2000-01-01T12:01:00.000 60 0 0 2 0 0"
        ]
      )

    assert {:ok, artifact} = interpolate(kvn, 15.0)
    assert [state] = artifact["spacecraft_states"]
    assert state["state_vector"]["position_km"] == [3.75, 0.0, 0.0]
    assert state["state_vector"]["velocity_km_s"] == [0.5, 0.0, 0.0]
    assert artifact["provenance"]["oem_interpolation"]["interpolation"]["fraction"] == 0.25
  end

  test "rejects duplicate and nonmonotonic epochs instead of reordering source samples" do
    assert {:error, {:invalid_field, "ephemeris_data.epochs_not_strictly_increasing"}} =
             linear_oem(sample_epochs: [0, 60, 60])
             |> interpolate(30.0)

    assert {:error, {:invalid_field, "ephemeris_data.epochs_not_strictly_increasing"}} =
             linear_oem(sample_epochs: [0, 120, 60])
             |> interpolate(30.0)
  end

  test "rejects malformed, nonfinite, unsupported, and mixed metadata inputs" do
    assert {:error, %Orbital.Ccsds.ParseError{reason: :invalid_number, keyword: "stateVector"}} =
             linear_oem()
             |> String.replace("7060 120 180", "NaN 120 180")
             |> interpolate(90.0)

    assert {:error, {:invalid_field, "REF_FRAME"}} =
             linear_oem(ref_frame: "ITRF")
             |> interpolate(90.0)

    assert {:error, {:invalid_field, "TIME_SYSTEM"}} =
             linear_oem(time_system: "UT1")
             |> interpolate(90.0)

    mixed_metadata =
      linear_oem() <>
        """
        META_START
        OBJECT_NAME = OTHER
        OBJECT_ID = OTHER-1
        CENTER_NAME = EARTH
        REF_FRAME = J2000
        TIME_SYSTEM = TAI
        START_TIME = 2000-01-01T12:03:00.000
        STOP_TIME = 2000-01-01T12:03:00.000
        META_STOP
        2000-01-01T12:03:00.000 7180 360 540 1 2 3
        """

    assert {:error,
            %Orbital.Ccsds.ParseError{reason: :time_system_mismatch, keyword: "TIME_SYSTEM"}} =
             interpolate(mixed_metadata, 90.0)
  end

  test "attaches source covariance only at an exact coepoch and never interpolates it" do
    assert {:ok, artifact} = interpolate(linear_oem() <> covariance_block(), 60.0)
    assert [state] = artifact["spacecraft_states"]
    evidence = artifact["provenance"]["oem_interpolation"]

    assert evidence["covariance"] == %{
             "present" => true,
             "matrix_present" => true,
             "epoch" => "2000-01-01T12:01:00.000",
             "reference_frame" => "EME2000",
             "status" => "source_matrix_preserved_not_interpolated"
           }

    assert state["quality"]["covariance_status"] ==
             "source_matrix_preserved_not_interpolated"

    assert state["quality"]["covariance_epoch"] == "2000-01-01T12:01:00.000"
    assert state["quality"]["covariance_unit_contract"]["declaration"] == "implicit_ccsds_units"
    assert state["quality"]["covariance_epoch_binding"]["matched"] == true
    assert state["quality"]["covariance_propagation_status"] == "metadata_only_not_propagated"
    assert state["quality"]["covariance_matrix_6x6"] |> List.flatten() |> length() == 36

    assert {:error, {:invalid_field, "covariance_epoch_binding"}} =
             interpolate(linear_oem() <> covariance_block(), 90.0)
  end

  test "preserves legacy sample-selection results when interpolation is not requested" do
    kvn = linear_oem()
    assert {:ok, default_artifact} = OrbitData.import_ccsds_oem(kvn)
    assert {:ok, explicit_first_artifact} = OrbitData.import_ccsds_oem(kvn, sample: :first)
    assert default_artifact == explicit_first_artifact
    refute Map.has_key?(default_artifact["provenance"], "oem_interpolation")

    assert default_artifact["provenance"]["sample_selection"] ==
             "single_ephemeris_sample_no_interpolation"

    assert [state] = default_artifact["spacecraft_states"]
    assert state["epoch"]["seconds"] == 0.0
    assert state["state_vector"]["position_km"] == [7000.0, 0.0, 0.0]
    refute Map.has_key?(state["metadata"], "oem_interpolation_evidence_id")
  end

  test "interpolate false preserves the default sample selection" do
    kvn = linear_oem()

    assert {:ok, default_artifact} = OrbitData.import_ccsds_oem(kvn, sample: :last)

    assert {:ok, explicit_false_artifact} =
             OrbitData.import_ccsds_oem(kvn, sample: :last, interpolate: false)

    assert explicit_false_artifact == default_artifact
    assert explicit_false_artifact["accepted_at"] == "2026-08-20T00:00:00Z"
    refute Map.has_key?(explicit_false_artifact["provenance"], "oem_interpolation")
  end

  test "wrapper JSON and schema validation preserve interpolation evidence" do
    source = %{
      "format" => "ccsds_oem_kvn",
      "content" => linear_oem(),
      "interpolate" => true,
      "strategy_epoch" => %{
        "seconds" => 90,
        "femtoseconds" => 0,
        "scale" => "utc"
      },
      "source_revision" => @revision,
      "quality" => %{"level" => "planning_accepted"}
    }

    assert {:ok, artifact} = OrbitData.import_orbit_data(source)
    assert {:ok, json} = OrbitData.export_simple_json(artifact)
    decoded = :json.decode(json)
    assert decoded == artifact

    assert {:ok, %{"schema_contract" => "accepted_planning_state.v1"}} =
             Orbital.Artifact.Catalog.validate(decoded,
               schema_contract: "accepted_planning_state.v1"
             )

    assert get_in(decoded, ["provenance", "oem_interpolation", "source", "source_revision"]) ==
             @revision
  end

  test "repeated imports and JSON exports are reproducible" do
    kvn = linear_oem()
    assert {:ok, first} = interpolate(kvn, 90.0)
    assert {:ok, second} = interpolate(kvn, 90.0)
    assert first == second
    assert {:ok, first_json} = OrbitData.export_simple_json(first)
    assert {:ok, second_json} = OrbitData.export_simple_json(second)
    assert first_json == second_json

    first_evidence = first["provenance"]["oem_interpolation"]
    second_evidence = second["provenance"]["oem_interpolation"]
    assert first_evidence["id"] == second_evidence["id"]

    assert first_evidence["source"]["content_identity"] ==
             second_evidence["source"]["content_identity"]
  end

  defp interpolate(kvn, seconds_since_j2000, opts \\ []) do
    OrbitData.import_ccsds_oem(
      kvn,
      Keyword.merge(
        [
          interpolate: true,
          strategy_epoch: Epoch.new!(seconds_since_j2000, :utc),
          source_revision: @revision
        ],
        opts
      )
    )
  end

  defp linear_oem(opts \\ []) do
    creation_date = Keyword.get(opts, :creation_date, "2026-08-20T00:00:00Z")
    start_time = Keyword.get(opts, :start_time, "2000-01-01T12:00:00.000")
    stop_time = Keyword.get(opts, :stop_time, "2000-01-01T12:02:00.000")
    usable_start_time = Keyword.get(opts, :usable_start_time, "2000-01-01T12:00:10.000")
    usable_stop_time = Keyword.get(opts, :usable_stop_time, "2000-01-01T12:01:50.000")
    sample_epochs = Keyword.get(opts, :sample_epochs, [0, 60, 120])

    metadata =
      [
        "OBJECT_NAME = LINEAR",
        "OBJECT_ID = LINEAR-1",
        "CENTER_NAME = EARTH",
        "REF_FRAME = #{Keyword.get(opts, :ref_frame, "EME2000")}",
        "TIME_SYSTEM = #{Keyword.get(opts, :time_system, "UTC")}",
        "START_TIME = #{start_time}",
        "STOP_TIME = #{stop_time}",
        if(usable_start_time, do: "USEABLE_START_TIME = #{usable_start_time}"),
        if(usable_stop_time, do: "USEABLE_STOP_TIME = #{usable_stop_time}"),
        "INTERPOLATION = HERMITE",
        "INTERPOLATION_DEGREE = 3"
      ]
      |> Enum.reject(&is_nil/1)
      |> Enum.join("\n")

    samples =
      case Keyword.get(opts, :sample_lines) do
        nil ->
          sample_epochs
          |> Enum.map(fn seconds ->
            timestamp = DateTime.add(~U[2000-01-01 12:00:00Z], seconds, :second)
            epoch = Calendar.strftime(timestamp, "%Y-%m-%dT%H:%M:%S.000")
            "#{epoch} #{7000 + seconds} #{2 * seconds} #{3 * seconds} 1 2 3"
          end)

        sample_lines ->
          sample_lines
      end
      |> Enum.join("\n")

    header =
      [
        "CCSDS_OEM_VERS = 2.0",
        if(creation_date, do: "CREATION_DATE = #{creation_date}"),
        "ORIGINATOR = OrbitalDynamicsInterpolationTest"
      ]
      |> Enum.reject(&is_nil/1)
      |> Enum.join("\n")

    """
    #{header}
    META_START
    #{metadata}
    META_STOP
    #{samples}
    """
  end

  defp covariance_block do
    """
    COVARIANCE_START
    EPOCH = 2000-01-01T12:01:00.000
    COV_REF_FRAME = EME2000
    1.0e-4
    0 2.0e-4
    0 0 3.0e-4
    4.0e-7 0 0 7.0e-8
    0 0 0 0 1.2e-8
    0 0 0 0 0 2.1e-8
    COVARIANCE_STOP
    """
  end

  defp sha256(bytes) do
    bytes
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end
end
