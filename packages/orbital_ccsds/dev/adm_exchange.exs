# Independent input for the pinned Orekit ADM reader, including both endpoint orders.
alias Orbital.Ccsds.{Adm.Block, Adm.Segment, Aem, Apm, Header}
dest = System.fetch_env!("ADM_EXCHANGE")
File.mkdir_p!(dest)
epoch = "2000-001T12:00:00"

for version <- ["1.0", "2.0"], family <- [:aem, :apm], reversed <- [false, true] do
  {a, b} = if reversed, do: {"SC_BODY_1", "EME2000"}, else: {"EME2000", "SC_BODY_1"}
  header = %Header{version: version, creation_date: epoch, originator: "EXCHANGE"}

  shared = %{
    "OBJECT_NAME" => "EXCHANGE",
    "OBJECT_ID" => "1999-001A",
    "TIME_SYSTEM" => "UTC",
    "CENTER_NAME" => "EARTH"
  }

  msg =
    case family do
      :aem ->
        m =
          Map.merge(shared, %{
            "REF_FRAME_A" => a,
            "REF_FRAME_B" => b,
            "START_TIME" => epoch,
            "STOP_TIME" => "2000-001T12:00:01",
            "ATTITUDE_TYPE" => "QUATERNION/DERIVATIVE",
            "INTERPOLATION_METHOD" => "LINEAR",
            "INTERPOLATION_DEGREE" => "1"
          })

        {m, c} =
          if version == "1.0",
            do:
              {Map.merge(m, %{"ATTITUDE_DIR" => "A2B", "QUATERNION_TYPE" => "FIRST"}),
               [0.8, 0.0, 0.0, 0.6, -0.006, 0.0, 0.0, 0.008]},
            else: {m, [0.0, 0.0, 0.6, 0.8, 0.0, 0.0, 0.008, -0.006]}

        rows = for e <- [epoch, m["STOP_TIME"]], do: List.to_tuple([e | c])
        %Aem{header: header, segments: [%Segment{metadata: m, samples: rows}]}

      :apm ->
        ep =
          if version == "1.0",
            do: [{"Q_FRAME_A", a}, {"Q_FRAME_B", b}, {"Q_DIR", "A2B"}],
            else: [{"REF_FRAME_A", a}, {"REF_FRAME_B", b}]

        fields =
          ep ++
            Enum.zip(~w(Q1 Q2 Q3 QC Q1_DOT Q2_DOT Q3_DOT QC_DOT), [
              0.0,
              0.0,
              0.6,
              0.8,
              0.0,
              0.0,
              0.008,
              -0.006
            ])

        %Apm{
          header: header,
          segments: [
            %Segment{
              metadata: shared,
              epoch: epoch,
              blocks: [%Block{type: "QUAT", fields: fields}]
            }
          ]
        }
    end

  for fmt <- [:kvn, :xml] do
    {:ok, bytes} = msg.__struct__.encode(msg, format: fmt)

    File.write!(
      Path.join(dest, "#{family}-#{version}-#{if reversed, do: "body-a", else: "body-b"}.#{fmt}"),
      bytes
    )
  end
end
