# Run from the attitude package on the pinned baseline build.
alias Orbital.Attitude.Baseline.Corpus
alias Orbital.Attitude.Baseline.Scenarios

# Choose the most wheel-holds with multiple simultaneous clip causes.
defmodule Tape do
  def acquisition(i) do
    name = "acquisition_#{i}"
    {model, initial, opts} = Scenarios.acquisition(i)

    %{"output" => output} =
      Corpus.record({name, {model, initial, Keyword.put(opts, :diagnostics, true)}})

    frozen = Corpus.path(name) |> File.read!() |> :json.decode() |> Map.fetch!("output")

    for key <- ~w(count final_state summary) do
      unless output[key] == frozen[key], do: raise("#{name} differs at #{key}")
    end

    rows = output["rows"]

    overlaps =
      for row <- Enum.drop(rows, -1),
          {request, h} <- Enum.zip(row["requested_wheel_nm"], row["wheel_momentum_nms"]),
          reduce: 0 do
        count ->
          rated = min(abs(request), 0.04)
          initial = if request < 0, do: -h, else: h
          reach = min(0.2, initial + rated)
          bound = 0.04 + (0.02 - 0.04) * (max(0.0, reach) / 0.0005 / 400)
          flags = [abs(request) > rated, rated > bound, min(rated, bound) > 0.2 - initial]
          if Enum.count(flags, & &1) >= 2, do: count + 1, else: count
      end

    {overlaps, name, Enum.zip(rows, output["guidance"])}
  end
end

{count, name, rows} = Enum.map(0..15, &Tape.acquisition/1) |> Enum.max()
IO.puts("#{name}: #{count} overlapping wheel-holds")

data =
  for {row, g} <- rows do
    fields =
      ~w(epoch_s quaternion body_rate_rad_s wheel_momentum_nms command_nm reaction_nm requested_wheel_nm applied_wheel_nm tracking_error_deg rate_error_deg_s)

    values =
      Enum.map(fields, &Map.fetch!(row, &1)) ++
        [g["quaternion"], g["spatial_rad_s"], g["spatial_rad_s2"]]

    [Enum.join(List.flatten(values), " "), "\n"]
  end

File.write!("../../crates/orbital_attitude_control/tests/data/#{name}.txt", data)
