defmodule Orbital.Estimation.Evidence.Product do
  @moduledoc "CCSDS OPM and Markdown projections of orbit determination evidence."
  alias Orbital.Ccsds.{Covariance, Header, Opm, Segment}
  alias Orbital.Foundation.Matrix
  alias Orbital.Foundation.Epoch

  def covariance(solution) do
    joint = solution["joint_covariance"]

    {lower, []} =
      Enum.map_reduce(1..length(joint["axes"]), joint["lower"], fn n, x -> Enum.split(x, n) end)

    full = Matrix.expand(lower)

    case joint["representation"] do
      "lower_factor" ->
        Matrix.covariance(full)

      "covariance" ->
        Enum.with_index(full, fn row, i ->
          Enum.take(row, i + 1) ++ Enum.drop(Enum.at(Matrix.transpose(full), i), i + 1)
        end)
    end
  end

  @doc "Recover Cartesian and supported force-parameter uncertainty at the solution epoch."
  def covariance_seed(%{"schema_contract" => "od_solution.v1"} = s, state) do
    with :ok <- Orbital.Estimation.Evidence.validate(s),
         joint = s["joint_covariance"],
         params = s["parameters"],
         axes = ~w(x y z vx vy vz) ++ Enum.map(params, & &1["id"]),
         units = ~w(km km km km/s km/s km/s) ++ Enum.map(params, & &1["unit"]),
         true <-
           Enum.all?(params, fn
             %{"id" => ["force", _, name], "unit" => unit}
             when name in ["drag_coefficient", "solar_radiation_pressure_coefficient"] ->
               unit == "1"

             _ ->
               true
           end),
         true <-
           state.epoch.seconds_since_j2000 == s["epoch"]["seconds_since_j2000"] and
             to_string(state.epoch.scale) == s["epoch"]["scale"] and
             to_string(state.frame.name) == s["frame"]["name"] and
             Tuple.to_list(state.position_km) ++ Tuple.to_list(state.velocity_km_s) == s["state"],
         true <- joint["axes"] == axes and joint["units"] == units do
      selected =
        for {%{"id" => ["force", index, name]}, i} <- Enum.with_index(params, 6),
            name in ["drag_coefficient", "solar_radiation_pressure_coefficient"],
            do: {i, {:force, index, String.to_existing_atom(name)}}

      indices = Enum.to_list(0..5) ++ Enum.map(selected, &elem(&1, 0))
      select = fn rows -> Enum.map(indices, &Enum.at(rows, &1)) end

      rep =
        case joint["representation"] do
          "lower_factor" ->
            {rows, []} =
              Enum.map_reduce(1..length(axes), joint["lower"], fn n, x -> Enum.split(x, n) end)

            {:factor,
             rows |> Matrix.expand() |> select.() |> Orbital.Foundation.SquareRoot.lower_factor()}

          "covariance" ->
            {:covariance, covariance(s) |> select.() |> Enum.map(select)}
        end

      Orbital.Astro.StateCovariance.new(state, rep, Enum.map(selected, &elem(&1, 1)))
    else
      false -> {:error, :od_covariance_binding}
      e -> e
    end
  end

  @doc "Project the six Cartesian axes. Supply object name, object ID, originator and UTC creation date."
  def opm(s, metadata, format) do
    frame = %{"eci_j2000" => "EME2000", "gcrf" => "GCRF"}[s["frame"]["name"]]

    with true <- is_binary(frame) and s["central_body"] == "earth",
         {:ok, scale} <- Epoch.parse_scale(s["epoch"]["scale"]),
         %{object_name: name, object_id: id, originator: org, creation_date: date} <- metadata do
      epoch = Epoch.new!(s["epoch"]["seconds_since_j2000"], scale)

      state =
        Map.new(Enum.zip(~w(X Y Z X_DOT Y_DOT Z_DOT), s["state"]))
        |> Map.put("EPOCH", Orbital.Ccsds.Epoch.format(epoch, 12))

      values =
        covariance(s) |> Enum.take(6) |> Matrix.pack() |> List.flatten() |> List.to_tuple()

      segment = %Segment{
        metadata: %{
          "OBJECT_NAME" => name,
          "OBJECT_ID" => id,
          "CENTER_NAME" => "EARTH",
          "REF_FRAME" => frame,
          "TIME_SYSTEM" => String.upcase(to_string(scale))
        },
        blocks: %{state: state},
        covariances: [%Covariance{values: values, cov_ref_frame: frame}]
      }

      Opm.encode(%Opm{header: %Header{creation_date: date, originator: org}, segments: [segment]},
        format: format
      )
    else
      false -> {:error, :unsupported_opm_frame}
      _ -> {:error, :invalid_opm_metadata}
    end
  end

  def markdown(%{solution: s, residuals: r}) do
    p = covariance(s)
    axes = s["joint_covariance"]["axes"]
    values = s["state"] ++ Enum.map(s["parameters"], & &1["value"])

    state =
      Enum.zip([axes, values, Matrix.diag(p), s["joint_covariance"]["units"]])
      |> Enum.map(fn {k, v, var, u} -> [cell(k), cell(v), cell(:math.sqrt(var)), cell(u)] end)

    convergence =
      for row <- s["convergence"],
          do:
            Enum.map(
              ~w(cost wrms prior_cost normalized_correction accepted edited invalid),
              &row[&1]
            )

    groups =
      for g <- s["statistics"],
          {c, i} <- Enum.with_index(g["components"]),
          do: [
            g["group"]["type"],
            g["group"]["station_id"],
            g["group"]["track_id"],
            i,
            c["count"],
            c["mean"],
            c["population_sd"],
            c["rms"],
            c["whitened_rms"]
          ]

    columns = r["columns"]
    dict = r["dictionaries"]
    statuses = List.to_tuple(dict["status"])

    flagged =
      Enum.zip(columns["index"], columns["status"])
      |> Enum.map(fn {i, k} -> {i, elem(statuses, k)} end)
      |> Enum.filter(fn {_, s} -> s in ~w(edited invalid) end)

    IO.iodata_to_binary([
      "# Orbit determination\n\n",
      s["method"],
      " at ",
      cell(s["epoch"]),
      " in ",
      cell(s["frame"]["name"]),
      ".\n\n## Solution\n\n",
      table(~w(Axis Estimate 1σ Unit), state),
      "\n## Correlation\n\n",
      table(axes, Matrix.correlation(p)),
      "\n## Fit diagnostics\n\n",
      if(convergence == [],
        do: ["Pre-gate NIS ", cell(s["summary"]["nis"]), "\n"],
        else: table(~w(Cost WRMS Prior Correction Accepted Edited Invalid), convergence)
      ),
      "\n## Residual statistics\n\nWhitening covariance ",
      if(s["method"] == "batch", do: "R", else: "S"),
      ".\n\n",
      table(~w(Type Station Track Component Count Mean Population-SD RMS Whitened-RMS), groups),
      "\n## Edited and invalid observations\n\n",
      to_string(length(flagged)),
      " total.\n\n",
      table(~w(Index Status), Enum.map(Enum.take(flagged, 20), &Tuple.to_list/1)),
      "\n## Configuration and inputs\n\n",
      table(
        ~w(Force Settings),
        Enum.take(s["configuration"]["forces"], 20)
        |> Enum.map(&[&1["model"], &1["settings"] || &1["identity"]])
      ),
      "\n",
      table(
        ~w(Setting Value),
        s["configuration"]
        |> Map.take(
          ~w(editing thresholds tolerance max_iterations warmup divergence_limit integrator relinearize smoother process_noise parameter_noise frame_policy)
        )
        |> Enum.sort()
        |> Enum.map(&Tuple.to_list/1)
      ),
      "\n",
      table(
        ~w(Input Format SHA-256),
        Enum.take(s["inputs"], 20)
        |> Enum.map(&[&1["path"] || &1["kind"], &1["format"], &1["sha256"]])
      )
    ])
  end

  defp table(headers, rows),
    do: [row(headers), row(List.duplicate("---", length(headers))), Enum.map(rows, &row/1)]

  defp row(values), do: ["| ", Enum.map_join(values, " | ", &cell/1), " |\n"]
  defp cell(nil), do: "—"
  defp cell(v) when is_binary(v), do: String.replace(v, "|", "\\|")
  defp cell(v), do: JSON.encode!(v)
end
