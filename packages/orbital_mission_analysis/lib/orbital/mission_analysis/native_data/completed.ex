defmodule Orbital.MissionAnalysis.NativeData.Completed do
  @moduledoc "A closed evidence partition already projected to report values (see `Orbital.MissionAnalysis.ReportData`)."
  @enforce_keys [:value]
  defstruct [:value]
end
