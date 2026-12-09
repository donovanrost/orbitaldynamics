alias Orbital.Ccsds.{Aem, Epoch, Header, Adm.Segment}

defmodule AdmBench do
  def run(fun, n) do
    t =
      for _ <- 1..3 do
        :erlang.garbage_collect()
        {t, {:ok, _}} = :timer.tc(fun)
        t / n
      end

    Enum.at(Enum.sort(t), 1)
  end
end

n = String.to_integer(System.get_env("ADM_ROWS", "100000"))
IO.puts("type, format, rows, encoded bytes, median decode/encode/view microseconds per row")

for type <-
      String.split(
        System.get_env("ADM_TYPES", "QUATERNION,QUATERNION/ANGVEL,EULER_ANGLE,SPIN"),
        ","
      ) do
  rows =
    for i <- 0..(n - 1) do
      epoch = Epoch.format(Orbital.Foundation.Epoch.new!(i, :tai), 0)

      components =
        case type do
          "QUATERNION" -> [0.0, 0.0, 0.6, 0.8]
          "QUATERNION/ANGVEL" -> [0.0, 0.0, 0.6, 0.8, 0.12, -0.34, 0.56]
          "EULER_ANGLE" -> [20.0, -40.0, 70.0]
          "SPIN" -> [10.0, 80.0, 45.0, 1.0]
        end

      List.to_tuple([epoch | components])
    end

  m = %{
    "OBJECT_NAME" => "TEST",
    "OBJECT_ID" => "2000-001A",
    "REF_FRAME_A" => "EME2000",
    "REF_FRAME_B" => "SC_BODY_1",
    "TIME_SYSTEM" => "TAI",
    "START_TIME" => elem(hd(rows), 0),
    "STOP_TIME" => elem(List.last(rows), 0),
    "ATTITUDE_TYPE" => type
  }

  m = if type == "EULER_ANGLE", do: Map.put(m, "EULER_ROT_SEQ", "ZXZ"), else: m
  s = %Segment{metadata: m, samples: rows}

  msg = %Aem{
    header: %Header{version: "2.0", creation_date: "2000-001T12:00:00", originator: "TEST"},
    segments: [s]
  }

  for fmt <- String.split(System.get_env("ADM_FORMATS", "kvn"), ",") do
    f = Map.fetch!(%{"kvn" => :kvn, "xml" => :xml}, fmt)
    {:ok, bytes} = Aem.encode(msg, format: f)

    IO.inspect(
      {type, f, n, byte_size(bytes), AdmBench.run(fn -> Aem.decode(bytes) end, n),
       AdmBench.run(fn -> Aem.encode(msg, format: f) end, n),
       AdmBench.run(fn -> Aem.attitude(s) end, n)}
    )
  end
end
