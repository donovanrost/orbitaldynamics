defmodule Orbital.MissionAnalysis.NativeData.Pending do
  @moduledoc "Raw callback diagnostics retained until their report boundary (see `Orbital.MissionAnalysis.ReportData`)."
  @enforce_keys [:value, :label]
  defstruct [:value, :label]
end
