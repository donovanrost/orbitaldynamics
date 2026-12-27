defmodule Orbital.Events.EventDetectors.Crosslink do
  @moduledoc """
  Catalog functions for simultaneous inertial geometry. The environment table
  uses absolute epoch seconds. An optional `:auxiliary` callback receives
  both states and returns {{acc_a, pose_a}, {acc_b, pose_b}} as single-row
  binaries, with empty binaries for omitted values.
  """
  alias Orbital.Events.{
    Crosslink,
    EventDetectors.Geometry,
    EventSearch.Function,
    EventSearch.Source
  }

  alias Orbital.Foundation.Epoch
  alias Orbital.Astro.Trajectory.Rows

  def line_of_sight(id, other, model, sky, opts),
    do: constraint(id, other, model, sky, :line_of_sight, opts)

  def usable(id, other, model, sky, opts), do: constraint(id, other, model, sky, :usable, opts)

  def constraint(id, %Source{} = other, model, sky, key, opts) do
    unless key == :usable or key in Crosslink.constraints(),
      do: raise(ArgumentError, "unknown crosslink constraint")

    if other.frame.orientation == :body_fixed,
      do: raise(ArgumentError, "inertial crosslink states required")

    {aux, opts} = Keyword.pop(opts, :auxiliary, fn _, _ -> {{<<>>, <<>>}, {<<>>, <<>>}} end)

    Function.new!(
      id,
      fn state ->
        with {:ok, b} <- Geometry.secondary(other, state) do
          t = Epoch.to_seconds(state.epoch)
          {{aa, pa}, {ab, pb}} = aux.(state, b)
          a = Crosslink.track(Rows.pack(state, t), aa, pa)
          b = Crosslink.track(Rows.pack(b, t), ab, pb)
          evaluate(model, a, b, sky, key)
        end
      end,
      [
        units: if(key in [:line_of_sight, :minimum, :maximum], do: "km", else: "normalized"),
        assumptions: %{
          "secondary" => Source.describe(other),
          "constraint" => Atom.to_string(key),
          "geometry" => "simultaneous_inertial_segment",
          "radii_km" => [model.a, model.b],
          "minimum_height_km" => model.height
        }
      ] ++ Keyword.put_new(opts, :condition, :nonnegative)
    )
  end

  defp evaluate(model, a, b, sky, key) do
    s = Crosslink.sample(model, a, b, sky)
    value = if key == :usable, do: s.margin, else: Map.get(s.margins, key)

    if value do
      ids = if key == :usable, do: s.binding, else: [key]

      {:ok, value, nil,
       %{"binding" => Enum.map(ids, &Atom.to_string/1), "range_km" => s.range_km}}
    else
      {:error, :disabled_crosslink_constraint}
    end
  rescue
    ArgumentError -> {:error, :invalid_crosslink_geometry}
  end
end
