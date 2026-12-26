defmodule OemSource do
  alias Orbital.Foundation.Epoch
  def origin, do: Orbital.Ccsds.Epoch.to_epoch("2024-01-01T12:00:00", "UTC") |> elem(1)
  def label(t), do: Orbital.Ccsds.Epoch.format(Epoch.add(origin(), t))

  def pv(t) do
    r = 7000.0
    w = :math.sqrt(398_600.4418 / (r * r * r))
    x = r * :math.cos(w * t)
    y = r * :math.sin(w * t)
    [x, y, 0.0, -w * y, w * x, 0.0]
  end

  def source(method, d, split \\ false) do
    """
    CCSDS_OEM_VERS = 3.0
    CREATION_DATE = 2024-01-01T12:00:00Z
    ORIGINATOR = EXAMPLE
    """ <>
      if split do
        ends = for i <- 0..12, do: 21600 * i + 30 * rem(i, 2)
        Enum.map_join(Enum.zip(ends, tl(ends)), fn {a, b} -> segment(method, d, a, b, "TEME") end)
      else
        segment(method, d, 0, 259_200, "GCRF")
      end
  end

  defp segment(method, d, a, b, frame) do
    """
    META_START
    OBJECT_NAME = TEST
    OBJECT_ID = TEST
    CENTER_NAME = EARTH
    REF_FRAME = #{frame}
    TIME_SYSTEM = UTC
    START_TIME = #{label(a)}
    STOP_TIME = #{label(b)}
    INTERPOLATION = #{method}
    INTERPOLATION_DEGREE = #{d}
    META_STOP
    """ <>
      Enum.map_join(
        Enum.uniq([a | Enum.to_list(((div(a, 60) + 1) * 60)..(b - 1)//60)] ++ [b]),
        fn t -> "#{label(t)} #{Enum.join(pv(t), " ")}\n" end
      )
  end
end
