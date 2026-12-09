defmodule CdmExamples do
  @moduledoc false
  def printed(name), do: File.read!(Path.join([__DIR__, "../test/fixtures/cdm", name]))

  def repaired(name) do
    text =
      printed(name)
      |> String.replace("−", "-")
      |> String.replace("32:212", "32.212")
      |> String.replace("TRACKS USED", "TRACKS_USED")

    case name do
      "p11-2.kvn" ->
        [line] = Regex.run(~r/^INCLINATION[^\n]*98\.9[^\n]*\n/m, text)

        text
        |> String.replace(line, "")
        |> String.replace("COMMENT Object2 State Vector", line <> "COMMENT Object2 State Vector")

      "p11-3.kvn" ->
        text
        |> String.replace("20.0 50.0 80.0", "20 50 80")
        |> String.replace(~r/\n(?=-[0-9])/, " ")
        |> String.replace(
          ~r/(DCP_SENSITIVITY_VECTOR_\w+)\s+(-[^\n]+?)\s+(\[.*?\])\n([+.0-9E-]+)/,
          "\\1 = \\2 \\4 \\3"
        )

      "p11-4.xml" ->
        text
        |> String.replace("covarianceMatrix>", "covarianceMatrixRTN>")
        |> String.replace("additionalParameters>", "physicalParameters>")

      _ ->
        text
    end
  end
end
