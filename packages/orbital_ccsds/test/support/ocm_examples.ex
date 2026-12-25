defmodule OcmExamples do
  @moduledoc false
  def source(i) do
    ext = if i < 20, do: "kvn", else: "xml"
    File.read!(Path.expand("../fixtures/ocm/g#{i}.#{ext}", __DIR__))
  end

  def collection do
    source(22)
    |> String.replace(original(22), repaired(22))
    |> String.replace(
      "<maneuverParameters>",
      "<spacecraftParameters><MASS>100</MASS></spacecraftParameters><maneuverParameters>"
    )
  end

  def original(22), do: Regex.run(~r/<ocm .*?<\/ocm>/s, source(22)) |> hd()
  def original(i), do: source(i)

  def repaired(15),
    do:
      String.replace(
        original(15),
        "TRAJ_REF_FRAME=ITRF2000",
        "TRAJ_REF_FRAME=ITRF2000\nTRAJ_TYPE = CARTPVA"
      )

  def repaired(16), do: String.replace(original(16), "= .357", "= 0.357")

  def repaired(17),
    do:
      original(17)
      |> String.replace(" ISP THR_MAG_SIGMA", " THR_ISP, THR_MAG_SIGMA")
      |> String.replace("[n/a, s, N", "[s, N")

  def repaired(18), do: String.replace(original(18), " .03 ", " 0.03 ")

  def repaired(22),
    do: String.replace(original(22), "TIME_RELATIVE MAN_DURA", "TIME_RELATIVE, MAN_DURA")

  def repaired(i), do: original(i)
end

defmodule OcmMaximal do
  @moduledoc false
  alias Orbital.Ccsds.{Header, Ocm, Ndm.Comprehensive.Block, Ocm.Fields}
  @epoch "2020-01-01T00:00:00"
  defp all(kind, overrides) do
    fields =
      Map.new(Fields.table(kind), fn {key, type, _, _} ->
        v =
          case type do
            :text -> "TEST"
            :vector -> {1.0, 0.0, 0.0}
            t when t in [:epoch, :tag] -> @epoch
            t when t in [:basis, :count, :positive_integer] -> 1
            [v | _] -> v
            _ -> 1.0
          end

        {key, v}
      end)

    %Block{kind: kind, fields: Map.merge(fields, overrides), comments: ["All fields"]}
  end

  def message do
    meta =
      all(:metadata, %{
        "TIME_SYSTEM" => "UTC",
        "OCM_DATA_ELEMENTS" => "ORB, PHYS, COV, COV, COV, COV, COV, MAN, MAN, PERT, OD, USER"
      })

    traj =
      all(:trajectory, %{
        "TRAJ_TYPE" => "CARTPV",
        "TRAJ_REF_FRAME" => "EME2000",
        "TRAJ_UNITS" => "[km,km,km,km/s,km/s,km/s]",
        "CENTER_NAME" => "EARTH",
        "ORB_AVERAGING" => "OSCULATING",
        "INTERPOLATION" => "LINEAR"
      })

    covs =
      for order <- ~w(LTM UTM FULL LTMWCC UTMWCC) do
        b =
          all(:covariance, %{
            "COV_TYPE" => "CARTP",
            "COV_ORDERING" => order,
            "COV_UNITS" => "[km,km,km]"
          })

        vals =
          if order in ~w(LTM UTM),
            do: [1.0, 0.0, 0.0, 1.0, 0.0, 1.0],
            else: [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0]

        %{b | rows: [List.to_tuple([@epoch | vals])]}
      end

    man =
      all(:maneuver, %{
        "DC_TYPE" => "TIME_AND_ANGLE",
        "MAN_COMPOSITION" => "TIME_RELATIVE,THR_X,THR_Y,THR_Z",
        "MAN_UNITS" => "[N,N,N]"
      })

    deploy = %Block{
      kind: :maneuver,
      fields: %{
        "MAN_ID" => "CHILD",
        "MAN_DEVICE_ID" => "DEPLOY",
        "MAN_COMPOSITION" => "TIME_RELATIVE,DEPLOY_ID"
      },
      rows: [{1.0, "CHILD"}]
    }

    %Ocm{
      header: %Header{
        creation_date: @epoch,
        originator: "TEST",
        message_id: "TEST",
        classification: "U",
        comments: ["Example"]
      },
      metadata: meta.fields,
      comments: meta.comments,
      trajectories: [%{traj | rows: [{@epoch, 7000.0, 0.0, 0.0, 0.0, 7.0, 0.0}]}],
      physical: all(:physical, %{}),
      covariances: covs,
      maneuvers: [%{man | rows: [{0.0, 1.0, 0.0, 0.0}]}, deploy],
      perturbations: all(:perturbations, %{}),
      orbit_determination: all(:orbit_determination, %{}),
      user_defined: %Block{kind: :user_defined, fields: %{"USER_DEFINED_NAME" => "A & B"}}
    }
  end
end
