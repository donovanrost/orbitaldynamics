defmodule Orbital.Bench.Validation.Residuals do
  @moduledoc false
  alias Orbital.Artifact.Catalog
  @files %{"model" => "model_validation_report", "rollup" => "validation_reference_fixtures"}
  @ranks ~w(worst_epoch_s limiting_epoch_s limiting_bound)
  @platforms ~w(mac arm64 amd64)

  def evidence,
    do: :orbital_evidence |> Application.app_dir("priv/validation/residuals.json") |> read()

  def read(path), do: path |> File.read!() |> JSON.decode!()

  def verify!(kind, live, calibration \\ evidence()) do
    name = Map.fetch!(@files, kind)
    bytes = File.read!("study_results/#{name}.json")
    frozen = JSON.decode!(bytes)

    for report <- [live, frozen] do
      "pass" = report["status"]
      {:ok, _} = Catalog.validate(report)
    end

    if kind == "rollup" do
      check_tolerances!(live, calibration["fixtures"])
      ^bytes = IO.iodata_to_binary([:json.encode(live), "\n"])
    end

    compare!(regression_cases(kind, live), regression_cases(kind, frozen), calibration["cases"])
  end

  # Local test builds may use another compiler. Keep the compiler in the
  # three-way comparison, where the same toolchain is required.
  defp regression_cases("model", report) do
    report =
      update_in(report, ["sources", "vallado.sgp4", "artifact", "cases", Access.all(), "run"], fn
        %{"profile" => "release", "compiler" => compiler} = run
        when is_binary(compiler) and compiler != "" ->
          Map.delete(run, "compiler")
      end)

    cases("model", report)
  end

  defp regression_cases("rollup", report), do: cases("rollup", report)

  def check_tolerances!(rollup, fixtures) do
    for r <- rollup["reports"], check <- r["checks"] do
      id = r["fixture_id"]
      field = check["field"]

      expected =
        case fixtures[id] do
          %{"basis" => "independent", "previous" => budgets} -> Map.get(budgets, field, 0)
          _ -> 0
        end

      unless expected == check["tolerance"], do: raise("unexpected tolerance for #{id}/#{field}")
    end
  end

  def compare!(live, frozen, rows) do
    for {id, current} <- live do
      row = Map.fetch!(rows, id)
      baseline = Map.fetch!(frozen, id)

      for {path, [actual, expected]} <- differences([current, baseline], [id]) do
        field = Enum.join(tl(path), "/")
        data = get_in(row, ["changes", field])

        unless data && permitted?(actual, expected, data) do
          raise "#{id}/#{field} changed from #{inspect(expected)} to #{inspect(actual)}"
        end
      end
    end

    same_keys!([live, frozen], [])
    :ok
  end

  defp permitted?(a, b, %{"values" => values, "spread" => spread, "unit" => unit} = row) do
    spread == spread(values) and
      if unit == "rank" do
        a in values and b in values
      else
        is_float(a) and is_float(b) and abs(a - b) <= allowance(row)
      end
  end

  def allowance(%{"values" => values}), do: 4 * spread(values)
  defp spread(values), do: Enum.max(values) - Enum.min(values)

  def measure!(captures) do
    identity =
      case Enum.uniq(Enum.map(captures, &Map.fetch!(&1, "corpus"))) do
        [digest] when is_binary(digest) -> digest
        _ -> raise "different validation corpora"
      end

    3 = length(captures)
    platforms = Map.new(Enum.zip(@platforms, Enum.map(captures, & &1["platform"])))

    for {name, pattern} <- [
          {"mac", ~r/^aarch64-apple/},
          {"arm64", ~r/^aarch64-.*linux/},
          {"amd64", ~r/^x86_64-.*linux/}
        ] do
      unless platforms[name]["arch"] =~ pattern, do: raise("unexpected platform #{name}")
    end

    for key <- ~w(otp elixir erts rust) do
      [_] = platforms |> Map.values() |> Enum.map(&Map.fetch!(&1, key)) |> Enum.uniq()
    end

    runs =
      for capture <- captures do
        Map.new(
          for kind <- ~w(model rollup native),
              {id, data} <- cases(kind, capture["reports"][kind]),
              do: {id, data}
        )
      end

    same_keys!(runs, [])

    rows =
      Map.new(hd(runs), fn {id, first} ->
        changes =
          for {[_ | path], values} <- differences(Enum.map(runs, &Map.fetch!(&1, id)), [id]),
              into: %{} do
            {unit, bound} = metric!(id, first, path)
            delta = spread(values)

            pair =
              for extreme <- [Enum.min(values), Enum.max(values)],
                  do: Enum.at(@platforms, Enum.find_index(values, &(&1 == extreme)))

            data = %{
              "values" => values,
              "spread" => delta,
              "pair" => pair,
              "unit" => unit,
              "budget" => bound
            }

            {Enum.join(path, "/"), data}
          end

        {id, %{"changes" => changes, "maxima" => maxima(changes)}}
      end)

    %{
      "fixtures" => read("../../tools/cross_platform/fixture_basis.json"),
      "corpus" => identity,
      "platforms" => platforms,
      "cases" => rows,
      "order" => @platforms,
      "basis" => %{
        "fixture" =>
          "Internal regression captures, including archived artifact observations. Exact on all three platforms. Capacity and mass retain separately specified engineering budgets.",
        "source" =>
          "Independent external reference checks or curated rollup. Drift measures the reported maximum absolute error.",
        "trajectory" =>
          "Independent reference trajectory. Each reported statistic is measured separately, including diagnostics.",
        "native" =>
          "Independent reference states and events. Component observations and errors are retained for diagnosis."
      }
    }
  end

  def maxima(changes) do
    changes
    |> Enum.group_by(fn {_, d} -> d["unit"] end)
    |> Map.new(fn {unit, entries} ->
      {field, _} = Enum.max_by(Enum.sort(entries), fn {_, d} -> d["spread"] end)
      {unit, field}
    end)
  end

  # Keep every non-residual field in the equality comparison. Catalog validates
  # content digests before we remove them from the cross-platform comparison.
  def cases("rollup", report) do
    rows = report["reports"]

    Map.new(rows, &{"fixture/" <> &1["fixture_id"], &1})
    |> Map.put("rollup", Map.put(report, "reports", Enum.map(rows, & &1["fixture_id"])))
  end

  def cases("native", report) do
    checks = Map.new(report["checks"], &{&1["field"], &1})
    true = map_size(checks) == length(report["checks"])
    %{"native" => Map.put(report, "checks", checks)}
  end

  def cases("model", report) do
    sources =
      Map.new(report["sources"], fn {id, s} ->
        artifact = Map.delete(s["artifact"], "native_sha256")

        stripped =
          if s["kind"] == "trajectory",
            do: Map.put(artifact, "cases", Enum.map(artifact["cases"], & &1["id"])),
            else: artifact

        {id,
         s |> Map.drop(~w(artifact_sha256 input_binding_sha256)) |> Map.put("artifact", stripped)}
      end)

    rows =
      for {id, s} <- report["sources"],
          s["kind"] == "trajectory",
          c <- s["artifact"]["cases"],
          into: %{},
          do: {"trajectory/#{id}/#{c["id"]}", c}

    groups =
      for {id, s} <- sources,
          s["kind"] != "trajectory",
          into: %{},
          do: {"source/" <> id, s["artifact"]}

    metadata =
      Map.new(sources, fn {id, s} ->
        {id, if(s["kind"] == "trajectory", do: s, else: Map.delete(s, "artifact"))}
      end)

    Map.merge(rows, groups) |> Map.put("model", Map.put(report, "sources", metadata))
  end

  defp same_keys!(maps, path) do
    keys = Enum.sort(Map.keys(hd(maps)))

    unless Enum.all?(tl(maps), &(Enum.sort(Map.keys(&1)) == keys)),
      do: raise("different fields at #{inspect(path)}")
  end

  defp differences([first | rest] = values, path) do
    cond do
      Enum.all?(rest, &(&1 === first)) ->
        []

      is_map(first) ->
        same_keys!(values, path)

        Enum.flat_map(first, fn {key, _} ->
          differences(Enum.map(values, &Map.fetch!(&1, key)), path ++ [key])
        end)

      is_list(first) ->
        unless Enum.all?(rest, &(length(&1) == length(first))),
          do: raise("length changed at #{inspect(path)}")

        values
        |> Enum.zip_with(&Function.identity/1)
        |> Enum.with_index()
        |> Enum.flat_map(fn {items, i} -> differences(items, path ++ [i]) end)

      Enum.all?(values, &is_float/1) or
          (List.last(path) in @ranks and Enum.all?(values, &is_number/1)) ->
        [{path, values}]

      true ->
        raise "exact value changed at #{inspect(path)}: #{inspect(values)}"
    end
  end

  defp metric!("trajectory/" <> _, c, ["quantities", q, field]) do
    quantity = c["quantities"][q]

    case field do
      k when k in @ranks ->
        {"rank", nil}

      k when k in ~w(margin max_ratio) ->
        {"ratio", 1}

      k when k in ~w(max rms limiting_residual) ->
        {quantity["unit"],
         get_in(c, ["policy", "limits", q, "bound"]) || quantity["limiting_bound"]}
    end
  end

  defp metric!("source/" <> id, c, ["groups", field, "max_error"]) do
    unit =
      cond do
        String.starts_with?(id, "cara.") -> "ratio"
        String.starts_with?(id, "erfa.") -> erfa_unit(field)
        true -> unit(field)
      end

    {unit, c["groups"][field]["tolerance"]}
  end

  defp metric!("native", c, ["checks", field, stat | _])
       when stat in ~w(observed error max_abs_error),
       do: {unit(field), c["checks"][field]["tolerance"]}

  defp metric!("native", _, [
         "checks",
         "access_timing.propagator_coupled_error_contract",
         "evidence" | path
       ]) do
    true = String.ends_with?(List.last(path), "_margin_deg")
    {"deg", nil}
  end

  defp metric!("native", _, ["event_comparisons" | path]) do
    case List.last(path) do
      "ratio" -> {"ratio", 1}
      k when k in ~w(epoch_s absolute_error_s signed_error_s max_absolute_error_s) -> {"s", nil}
    end
  end

  defp metric!(id, _, path), do: raise("unexpected drift at #{id} #{inspect(path)}")

  defp erfa_unit(field) when field in ~w(c2t06a.13 c2t06a.23 c2t06a.32), do: "matrix element"

  defp erfa_unit(field) when field in ~w(xys06a.s xys06a.y ee06a.value eo06a.value hd2ae.e),
    do: "rad"

  defp erfa_unit(field), do: raise("unknown ERFA unit for #{field}")

  defp unit(field) do
    cond do
      String.ends_with?(field, "_m") -> "m"
      String.ends_with?(field, "_m_s") -> "m/s"
      String.ends_with?(field, "_s") -> "s"
      true -> raise "unknown unit for #{field}"
    end
  end

  def markdown(evidence) do
    platforms =
      for key <- evidence["order"] do
        p = evidence["platforms"][key]

        "| #{key} | #{p["os"]} | #{p["arch"]} | #{p["libc"]} | #{p["build_s"]} (#{p["build_kind"]}) | #{p["run_s"]} |"
      end

    clean = evidence["clean_run"]
    [digest] = clean |> Map.values() |> Enum.map(& &1["corpus"]) |> Enum.uniq()

    rows = Enum.sort(evidence["cases"])
    changes = for {id, row} <- rows, {field, d} <- Enum.sort(row["changes"]), do: {id, field, d}

    table =
      for {id, row} <- rows, id not in ~w(model rollup) do
        entries =
          for {unit, field} <- Enum.sort(row["maxima"]) do
            d = row["changes"][field]
            "`#{field}` #{d["spread"]} #{unit} (#{Enum.join(d["pair"], " → ")})"
          end

        "| `#{id}` | #{map_size(row["changes"])} | #{if entries == [], do: "0", else: Enum.join(entries, "<br>")} |"
      end

    exceptions =
      for {id, field, d} <- changes,
          d["unit"] != "rank",
          is_number(d["budget"]),
          allowance(d) > 0.01 * d["budget"] do
        "| `#{id}` | `#{field}` | #{d["unit"]} | #{d["spread"]} | #{d["budget"]} | #{Float.round(100 * allowance(d) / d["budget"], 3)}% |"
      end

    """
    # Cross-platform validation residuals

    All three live runs passed. The 234 reference fixtures reproduced byte for byte.
    Across the [model report](model_validation_report.md) and the underlying access and
    eclipse verifier, #{length(changes)} scalar fields differed. The
    [measurement file](../packages/orbital_evidence/priv/validation/residuals.json)
    records triples in mac, arm64, amd64 order, plus the extreme pair, units and applicable budgets.

    | Run | OS | Target | C library | Build (s) | Warm corpus (s) |
    |---|---|---|---|---:|---:|
    #{Enum.join(platforms, "\n")}

    The clean verification run used an incremental macOS build (#{clean["mac"]["build_s"]} s) and fresh
    Linux builds (#{clean["arm64"]["build_s"]} s on arm64 and #{clean["amd64"]["build_s"]} s on amd64). Warm validation took
    #{clean["mac"]["run_s"]} s, #{clean["arm64"]["run_s"]} s and #{clean["amd64"]["run_s"]} s respectively.
    Its source digest was `#{digest}`.

    Build time includes setup and compilation. Warm wall time covers live fixture
    generation, model regeneration, a second independent call to the
    native verifier and validation. It excludes VM startup and writing the capture.
    Both Linux runs use Debian trixie for matching compiler and runtime libraries.
    The [image recipe](../tools/cross_platform/Dockerfile) pins the indexes for
    Elixir 1.20.4, OTP 29.0.5 and Rust 1.100.0 and lists each platform manifest.
    Linux also builds the optional gravity field and platform kernels, alongside
    the standard native dependencies and EXLA. The corpus does not exercise EXLA.
    The amd64 guest ran under
    QEMU on Apple silicon (`/proc/1/exe` reported `/opt/orb/qemu-x86_64`).
    Its kernel CPU listing describes
    ARM, while the guest loader reports x86-64-v3 support. Neither identifies the
    executed math function variant. These measurements do not cover physical x86,
    Windows, musl or other library versions.

    ## Regression rule

    Each platform must first pass the original independent acceptance checks. For each
    floating statistic, compare the live value with its frozen value using an absolute
    allowance of **4 × (largest − smallest)** across the three runs, without decimal
    rounding. The factor reserves two bits as an engineering hedge. Three observations
    give only a lower bound on possible variation. A zero spread requires equality.
    Measure ratios directly against a unit budget. Diagnostics have no scientific bound.
    For worst epochs and limiting samples accept only the recorded alternatives.
    Catalog validation checks each report's derived hashes before payload comparison.
    Input identities, configurations, discrete outcomes and counts remain exact.
    The local compiler name is build metadata. Calibration requires matching
    toolchains, while ordinary tests accept another nonempty compiler name.

    The [fixture audit](../tools/cross_platform/fixture_basis.json) identifies the previous
    tolerances. All 58 internal scalar and vector checks with slack reproduced their
    expectations exactly on every platform. Four times their largest component error
    is zero. The independent mass sums and rate × usable duration retain their budgets.
    All 6,524 native checks are graded against their own policies. Their individual
    differences are diagnostic, while the frozen report grades their grouped maxima.

    ## Investigation

    A drift allowance above 1% of a scientific bound triggers review. The table lists
    every such statistic, including dimensionless ratios of the same measurements.

    | Case | Field | Unit | Spread | Budget | Allowance / budget |
    |---|---|---|---:|---:|---:|
    #{Enum.join(exceptions, "\n")}

    The ERFA routine tolerances target floating-point agreement. The spread in
    the Y pole coordinate residual equals 2⁻⁵⁴ rad. The experiment did not isolate
    the intermediate responsible for that difference. The long
    Vallado orbit amplifies small trigonometric differences over the extended arc.
    The two STM peak samples exchange rank near the rounding floor. Neither change
    affects the grade. Between the two Linux architectures only the third dilution
    maximum differs, by 1.11e-16 in relative error.

    ### Cost of a common math implementation

    A Rust-only trial used libm 0.2.16 for SGP4 sine, cosine, atan2 and powf
    and Earth orientation sine and cosine. The 166 Vallado differences between
    macOS and Linux ARM disappeared. All 3,234 access and eclipse differences and
    all differing ERFA groups remained. These calculations also call VM math.

    The [catalog benchmark](../packages/orbital_sgp4/dev/catalog_bench.exs) used
    2,000 objects, 120 one-minute epochs, 200-object tiles and two schedulers on
    macOS. Three alternating baseline and trial runs each discarded the first
    batch and kept five warm batches. The median for 240,000 states increased from
    38,368 to 56,280 microseconds. Throughput fell 31.8%, from 6.255 to 4.264 million
    states/s. Removing a micrometre of within-budget variation does not justify that cost.

    In a separate diagnostic run on both ARM hosts, substituting Rust libm 0.2.16
    for scalar and paired trigonometry, powers, exponentials, logarithms and error
    functions removed the Earth orientation, station, propagation, STM and native
    event differences. Paired sine and cosine mattered. Without substituting that
    pair on macOS, the extended orbit still differed by 1.095 micrometres. With
    the pair, both maxima were 0.00011545047163963318 m. Only two external group
    differences remained, in dilution and three-dimensional collision counts,
    each 2.22e-16 in relative error. Their exact source remains unresolved.
    The substitution changed seven internal drag checks on macOS. They agreed
    exactly with the standard math libraries on the three measured platforms.
    Recheck them when changing math libraries.

    - `fixture.propagator.j2_drag.earth_400km_24h_step_convergence` covers
      `coarse_final_position_km`, `coarse_final_velocity_km_s`,
      `fine_final_position_km`, `fine_final_velocity_km_s`,
      `coarse_fine_position_delta_km` and `coarse_fine_velocity_delta_km_s`.
    - `fixture.propagator.two_body_drag.earth_400km_600s` covers `final_velocity_km_s`.


    A library cannot choose the math implementation of its host VM.
    Production math is unchanged.
    Rust libm does not guarantee correct rounding. The [glibc accuracy goals](https://sourceware.org/glibc/manual/latest/html_node/Errors-in-Math-Functions.html)
    allow last-bit differences for ordinary transcendental functions.

    ## Rerun

    On macOS arm64 with the repository toolchain, Rust 1.100.0, Docker and amd64
    emulation, run `tools/cross_platform/run` from the root with a clean checkout.
    This manual check uses the staged source tree and builds one Linux target at a
    time. Network access is needed for image and dependency setup. The corpus runs
    offline. No container is started by the test suite. Stage all source edits
    first, including new files under `packages/` and `tools/`.

    Verification exits 0 when measurements and source identity reproduce. It
    checks measurements first. Changed measurements or failed validation exit 1.
    Exit 2 means the measurements reproduced on a different source tree.
    Invalid command arguments exit 64.
    Captures from different trees cannot be combined in either mode.

    For faster repeats, `tools/cross_platform/run verify --reuse-build` uses
    per-architecture Docker volumes for Mix build products and dependencies.
    The first run populates the caches. Source extraction is always fresh.
    This mode skips the two optional kernel builds. To reproduce incremental
    captures use `tools/cross_platform/run measure --reuse-build`.
    Reusing builds preserves the last clean timings and their source digest
    only when the measurements match. Changed results need a clean run.

    For a deliberate recalibration run `tools/cross_platform/run measure`. Inspect the
    three captures, candidate JSON and Markdown in `tmp/residuals/`. Review all
    changed fields and budget fractions before copying the two generated files to
    their tracked paths. Stage them, then rerun verification. The source digest
    covers package code, locked inputs, fixtures and truth bundles, excluding this
    evidence and Markdown. Verification compares measurements separately from timings.

    ## Case maxima

    Each row reports the number of changed scalar fields and the largest absolute
    difference **per unit**. Arrows run from minimum to maximum, with ties resolved
    in capture order. Rank entries describe the time separation in seconds between
    competing maxima. Curated model sources repeat the corresponding fixture checks.

    | Case | Changed | Maximum by unit and platform pair |
    |---|---:|---|
    #{Enum.join(table, "\n")}
    """
  end
end
