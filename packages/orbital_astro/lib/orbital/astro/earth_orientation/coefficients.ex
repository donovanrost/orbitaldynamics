defmodule Orbital.Astro.EarthOrientation.Coefficients do
  @moduledoc false
  files =
    for name <- [:xls, :xpl, :s0, :s1, :s2, :s3, :s4] do
      path = Path.expand("../../../../priv/earth_orientation/#{name}.txt", __DIR__)
      @external_resource path
      bytes = File.read!(path)

      rows =
        for line <- String.split(bytes, "\n", trim: true) do
          line
          |> String.split()
          |> Enum.map(fn token ->
            case Integer.parse(token) do
              {int, ""} -> int
              _ -> String.to_float(token)
            end
          end)
          |> List.to_tuple()
        end

      def unquote(name)(), do: unquote(Macro.escape(Enum.reverse(rows)))
      {Path.basename(path), bytes}
    end

  @dataset Orbital.Artifact.Dataset.collection!(
             %{
               "kind" => "erfa.iau2006_2000a_coefficients",
               "version" => "2.0.1",
               "source" => "https://github.com/liberfa/erfa",
               "provenance" => %{"routines" => ["nut00a", "s06"]}
             },
             files
           )
  unless @dataset.sha256 == "59bdff8154c0230b57e78ede7357b4cc280696d51335c51d562801d01513f299",
    do: raise("ERFA coefficient files differ from the pinned digest")

  def dataset, do: @dataset
end
