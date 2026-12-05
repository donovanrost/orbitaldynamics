defmodule OrbitalOracle.Volatile do
  @moduledoc """
  Paths that legitimately vary between runs and are ignored by the diff. A pattern is
  `{file_glob, segments, reason}`: `file_glob` matches the corpus-relative file path with `*`
  wildcards, `segments` is a list of JSON path segments where `"*"` matches any one segment, and a
  pattern covers every path that has it as a prefix.

  Add entries only after the determinism check (two generates, one diff) shows the field varying,
  and record the decision in refactor/DECISIONS.md.
  """

  @patterns [
    {"study_results/*.json", ["run", "started_at"], "wall-clock run start"},
    {"study_results/*.json", ["run", "completed_at"], "wall-clock run end"},
    {"study_results/*.json", ["run", "duration_ms"], "wall-clock duration"},
    {"study_results/*.json", ["run", "metadata", "phase_timings_ms"], "wall-clock phase timings"},
    {"study_results/*.json", ["execution_report", "phase_timings_ms"],
     "wall-clock phase timings"},
    {"study_results/*.json", ["payload_metrics", "artifact_body_bytes"],
     "byte count of a body that embeds timings"},
    {"study_results/*.json", ["payload_metrics", "sections", "run", "bytes"],
     "byte count of a section that embeds timings"},
    {"study_results/*.json", ["payload_metrics", "sections", "execution_report", "bytes"],
     "byte count of a section that embeds timings"},
    {"mission/*/*.json", ["cases", "*", "observed_elapsed_ms"], "wall-clock case duration"}
  ]

  @doc "True when `path` (list of segments) in corpus file `file` is covered by a volatile pattern."
  def volatile?(file, path) do
    Enum.any?(@patterns, fn {glob, pattern, _reason} ->
      file_match?(glob, file) and prefix?(pattern, path)
    end)
  end

  defp file_match?(glob, file) do
    regex =
      glob
      |> Regex.escape()
      |> String.replace("\\*", "[^/]*")
      |> then(&Regex.compile!("^" <> &1 <> "$"))

    Regex.match?(regex, file)
  end

  defp prefix?([], _path), do: true
  defp prefix?(_pattern, []), do: false
  defp prefix?(["*" | p], [_ | rest]), do: prefix?(p, rest)
  defp prefix?([seg | p], [seg | rest]), do: prefix?(p, rest)
  defp prefix?(_, _), do: false
end
