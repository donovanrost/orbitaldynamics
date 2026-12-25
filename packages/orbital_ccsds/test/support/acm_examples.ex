defmodule AcmExamples do
  @moduledoc false
  alias Orbital.Ccsds.{Acm, Ndm.Comprehensive.Block}
  @root Path.expand("../fixtures", __DIR__)
  def collection, do: File.read!(Path.join(@root, "adm/g12.xml"))
  def bytes("g12"), do: Regex.run(~r/<acm .*?<\/acm>/s, collection()) |> hd()
  def bytes(name), do: File.read!(Path.join(@root, "acm/#{name}.kvn"))

  def message(name) do
    {:ok, m} = Acm.decode(bytes(name))
    m
  end

  def maximal do
    m = message("exchange")
    [a | rest] = m.attitudes
    add = fn b, f -> %{b | fields: Map.merge(b.fields, f)} end

    a =
      add.(a, %{
        "ATT_ID" => "A",
        "ATT_PREV_ID" => "B",
        "ATT_BASIS" => "PREDICTED",
        "ATT_BASIS_ID" => "C"
      })

    extra =
      for {type, n} <- [{"ANGVEL", 3}, {"Q_DOT", 4}, {"EULER_RATE", 3}, {"GYRO_BIAS", 3}] do
        %Block{
          kind: :attitude,
          fields: %{
            "REF_FRAME_A" => "EME2000",
            "REF_FRAME_B" => "SC_BODY_1",
            "ATT_TYPE" => type,
            "NUMBER_STATES" => n
          },
          rows: [List.to_tuple([0.0 | List.duplicate(1.0, n)])]
        }
      end

    covs =
      for {type, n} <- [
            {"ANGLE", 3},
            {"ANGLE_ANGVEL", 6},
            {"QUATERNION", 4},
            {"QUATERNION_GYROBIAS", 7}
          ] do
        %Block{
          kind: :covariance,
          fields: %{
            "COV_TYPE" => type,
            "COV_ID" => type,
            "COV_PREV_ID" => "C",
            "COV_BASIS" => "SIMULATED",
            "COV_BASIS_ID" => "S"
          },
          rows: [List.to_tuple([0.0 | List.duplicate(1.0, n)])]
        }
      end

    [man | others] = m.maneuvers
    man = add.(man, %{"MAN_ID" => "M", "MAN_PREV_ID" => "P", "ACTUATOR_USED" => "THRUSTER"})

    ad =
      add.(m.determination, %{
        "AD_ID" => "D",
        "AD_PREV_ID" => "P",
        "ATTITUDE_STATES" => "EULER_ANGLES",
        "EULER_ROT_SEQ" => "XYZ",
        "SIGMA_U" => 0.1,
        "SIGMA_V" => 0.2,
        "RATE_PROCESS_NOISE_STDDEV" => 0.3
      })

    meta =
      Map.merge(m.metadata, %{
        "CATALOG_NAME" => "CAT",
        "OBJECT_DESIGNATOR" => "1",
        "ORIGINATOR_POC" => "POC",
        "ORIGINATOR_POSITION" => "Lead",
        "ORIGINATOR_PHONE" => "123",
        "ORIGINATOR_EMAIL" => "ops@example.org",
        "ORIGINATOR_ADDRESS" => "Office",
        "ODM_MSG_LINK" => "ODM",
        "START_TIME" => 0.0,
        "STOP_TIME" => 100.0,
        "TAIMUTC_AT_TZERO" => 32.0,
        "NEXT_LEAP_EPOCH" => "2006-01-01T00:00:00",
        "NEXT_LEAP_TAIMUTC" => 33.0,
        "ACM_DATA_ELEMENTS" =>
          Enum.join(
            List.duplicate("ATT", 10) ++
              ["PHYS"] ++ List.duplicate("COV", 6) ++ ~w(MAN MAN MAN AD USER),
            ", "
          )
      })

    %{
      m
      | header: %{
          m.header
          | classification: "PUBLIC",
            message_id: "EXAMPLE",
            comments: ["header"]
        },
        comments: ["metadata"],
        metadata: meta,
        attitudes: [a | rest] ++ extra,
        physical: add.(m.physical, %{"DRAG_COEFF" => 2.2}),
        covariances: m.covariances ++ covs,
        maneuvers: [man | others],
        determination: ad
    }
  end
end
