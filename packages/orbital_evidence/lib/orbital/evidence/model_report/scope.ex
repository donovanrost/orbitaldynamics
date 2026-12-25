defmodule Orbital.Evidence.ModelReport.Scope do
  @moduledoc "Verify every declared sample against its isolated, dataset-bound measurement."

  def valid?(%{"scope" => %{"regions" => [_ | _] = regions}}, links, sources) do
    Enum.all?(regions, fn region ->
      region["evidence"] != [] and
        Enum.all?(region["evidence"], fn ref ->
          isolated?(links, ref) and
            measurement(sources[ref["source"]], ref["case"]) ==
              {region["parameters"], region["tolerances"]}
        end)
    end)
  end

  def valid?(claim, _, _), do: not Map.has_key?(claim, "scope")

  # The report builder verifies dataset membership for every link first.
  defp isolated?(links, %{"source" => source, "case" => id}) do
    Enum.any?(links, fn link ->
      link["source"] == source and link["case"] == id and link["with"] == [] and
        link["status"] == "pass" and link["kind"] != "curated"
    end)
  end

  defp measurement(
         %{"kind" => "external_fixture", "parameters" => parameters, "artifact" => artifact},
         _
       ) do
    {parameters, Map.new(artifact["groups"], fn {name, group} -> {name, group["tolerance"]} end)}
  end

  defp measurement(%{"kind" => "trajectory", "artifact" => artifact}, id) do
    row = Enum.find(artifact["cases"], &(&1["id"] == id))

    with %{"kind" => "constant", "limits" => limits} <- row["policy"],
         %{"parameters" => parameters} <- row["run"] do
      bounds =
        Map.new(limits, fn {name, limit} ->
          {name <> "_" <> String.replace(limit["unit"], "/", "_"), limit["bound"]}
        end)

      {parameters, bounds}
    else
      _ -> :invalid
    end
  end

  defp measurement(_, _), do: :invalid
end
