defmodule Orbital.Lifetime.Weather do
  @moduledoc false
  alias Orbital.Lifetime.Forecast
  alias Orbital.Astro.ReferenceData.MsisWeather

  def sources(input, opts, c) do
    cases =
      cond do
        opts[:weather] && (Map.has_key?(input, "cases") or opts[:forecast] != nil) ->
          raise ArgumentError, "conflicting weather sources"

        opts[:weather] ->
          opts[:weather]

        Map.has_key?(input, "cases") ->
          if opts[:forecast], do: raise(ArgumentError, "conflicting forecast")

          unless is_map(input["cases"]), do: raise(ArgumentError, "cases must be a map")

          Map.new(input["cases"], fn
            {name, rows} when is_list(rows) -> {name, MsisWeather.profile!(rows)}
            {name, band} -> {name, MsisWeather.band!(band)}
          end)

        true ->
          forecast = opts[:forecast] || Forecast.shipped()

          Map.new(~w(low nominal high), fn name ->
            {name, Forecast.weather!(forecast, name, c.epoch + c.limit)}
          end)
      end

    unless is_map(cases) and map_size(cases) > 0 and
             Enum.all?(cases, fn {name, w} ->
               is_binary(name) and String.valid?(name) and name not in ["", "all"] and
                 is_struct(w, MsisWeather)
             end),
           do: raise(ArgumentError, "expected named weather cases")

    cases
  end

  def json(v) when is_map(v), do: Map.new(v, fn {k, x} -> {to_string(k), json(x)} end)
  def json(v) when is_list(v), do: Enum.map(v, &json/1)
  def json(v) when is_atom(v) and v not in [true, false, nil], do: Atom.to_string(v)
  def json(v), do: v
end
