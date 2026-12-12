defmodule Orbital.Astro.Propagators.Numerical.Variational do
  @moduledoc false
  alias Orbital.Foundation.Vector3
  @zero {0.0, 0.0, 0.0}
  @step 6.0e-6
  @max_parameters 16
  @max_elements 2_400_000

  def width(selectors) when is_list(selectors) do
    with true <- Enum.count_until(selectors, @max_parameters + 1) <= @max_parameters,
         widths <- Enum.map(selectors, &selector_width/1),
         false <- :invalid in widths do
      {:ok, 6 + Enum.sum(widths)}
    else
      _ -> {:error, :invalid_parameter_layout}
    end
  end

  def width(_), do: {:error, :invalid_parameter_layout}
  defp selector_width({:force, i, name}) when is_integer(i) and i >= 0 and is_atom(name), do: 1
  defp selector_width({:maneuver, _, name}) when is_atom(name), do: 1
  defp selector_width(_), do: :invalid
  def budget(elements) when elements <= @max_elements, do: :ok
  def budget(_), do: {:error, :batch_limit}

  def initial(n) do
    basis = [{1.0, 0.0, 0.0}, {0.0, 1.0, 0.0}, {0.0, 0.0, 1.0}]
    zeros = [@zero, @zero, @zero]
    {basis ++ zeros ++ List.duplicate(@zero, n), zeros ++ basis ++ List.duplicate(@zero, n)}
  end

  def matrix({rs, vs}) do
    for vectors <- [rs, vs], axis <- 0..2, col <- vectors, do: elem(col, axis)
  end

  def compile(forces, selectors, policy) do
    with {:ok, _} <- width(selectors),
         true <- policy in [:analytic, :central_difference],
         true <- Enum.uniq(selectors) == selectors,
         true <-
           Enum.all?(selectors, fn
             {:force, i, _} -> i < length(forces)
             {:maneuver, _, _} -> true
           end) do
      {forces, stage_plan} = Orbital.Astro.Environment.StagePositions.plan(forces)

      Enum.with_index(forces)
      |> Enum.reduce_while({[], []}, fn {{mod, p}, index}, {callbacks, methods} ->
        selected = for {{:force, ^index, name}, j} <- Enum.with_index(selectors), do: {name, j}
        names = Enum.map(selected, &elem(&1, 0))
        desc = mod.describe(p)

        case prepare(mod, p, desc, names, policy) do
          {:ok, callback, method} ->
            callback =
              if stage_plan != nil and
                   not (function_exported?(mod, :position_handles, 1) or
                          function_exported?(mod, :orientation_handle, 1)),
                 do: fn t, r, v, _ -> callback.(t, r, v, nil) end,
                 else: callback

            {:cont,
             {[{callback, Enum.map(selected, &elem(&1, 1))} | callbacks], [method | methods]}}

          error ->
            {:halt, error}
        end
      end)
      |> case do
        {callbacks, methods} when is_list(callbacks) ->
          callbacks = Enum.reverse(callbacks)

          {:ok,
           fn t, rs, vs ->
             with {:ok, stage} <- stage_at(stage_plan, t),
                  do: rhs(callbacks, t, rs, vs, length(selectors), stage)
           end, Enum.reverse(methods)}

        error ->
          error
      end
    else
      false -> {:error, :invalid_variational_configuration}
      error -> error
    end
  end

  defp stage_at(nil, _), do: {:ok, nil}
  defp stage_at(plan, t), do: plan.(t)

  defp prepare(mod, p, desc, names, policy) do
    cond do
      names -- Map.get(desc, :estimable_parameters, []) != [] ->
        {:error, {:unsupported_parameter, mod}}

      function_exported?(mod, :partials, 6) ->
        result =
          if function_exported?(mod, :prepare_partials, 2),
            do: mod.prepare_partials(p, policy),
            else: {:ok, p, :analytic}

        with {:ok, prepared, method} <- result do
          {:ok, fn t, r, v, stage -> mod.partials(prepared, t, r, v, stage, names) end, method}
        end

      names != [] ->
        {:error, {:missing_parameter_partials, mod}}

      policy == :central_difference ->
        pos = Map.get(desc, :position_only, false)

        {:ok, fn t, r, v, stage -> difference(mod, p, t, r, v, pos, stage) end,
         {:central_difference, @step}}

      true ->
        {:error, {:unsupported_output, {:stm, mod}}}
    end
  end

  defp difference(mod, p, t, r, v, pos, stage) do
    f = fn x, y ->
      case mod.acceleration(p, t, x, y, stage) do
        {:error, _} = error -> throw({:partial, error})
        a -> a
      end
    end

    {f.(r, v), jacobian(r, &f.(&1, v)), if(pos, do: nil, else: jacobian(v, &f.(r, &1))), []}
  catch
    {:partial, error} -> error
  end

  defp jacobian(x, f) do
    cols =
      for i <- 0..2 do
        s = elem(x, i)
        h = @step * max(1.0, abs(s))

        Vector3.scale(
          Vector3.subtract(f.(put_elem(x, i, s + h)), f.(put_elem(x, i, s - h))),
          0.5 / h
        )
      end

    for(i <- 0..2, col <- cols, do: elem(col, i)) |> List.to_tuple()
  end

  defp rhs(callbacks, t, [r | rs], [v | vs], n, stage) do
    {a, ar, av, dp} =
      Enum.reduce(callbacks, {nil, nil, nil, List.duplicate(@zero, n)}, fn {f, indices},
                                                                           {a, ar, av, dp} ->
        case f.(t, r, v, stage) do
          {:error, _} = error ->
            throw({:partial, error})

          {acc, gr, gv, params} when length(params) == length(indices) ->
            sources =
              Enum.zip_reduce(indices, params, dp, fn i, x, cols ->
                List.replace_at(cols, i, x)
              end)

            {if(a, do: Vector3.add(a, acc), else: acc), sum(ar, gr), sum(av, gv), sources}

          _ ->
            throw({:partial, {:error, :invalid_force_partials}})
        end
      end)

    values =
      Enum.zip_with(rs, vs, fn dr, dv ->
        gr = product(ar, dr)
        if av, do: Vector3.add(gr, product(av, dv)), else: gr
      end)

    if n == 0 do
      [a | values]
    else
      {phi, s} = Enum.split(values, 6)
      [a | phi ++ Enum.zip_with(s, dp, &Vector3.add/2)]
    end
  catch
    {:partial, error} -> error
  end

  defp sum(nil, b), do: b
  defp sum(a, nil), do: a
  defp sum(a, b), do: for(i <- 0..8, do: elem(a, i) + elem(b, i)) |> List.to_tuple()

  defp product({a, b, c, d, e, f, g, h, i}, {x, y, z}),
    do: {a * x + b * y + c * z, d * x + e * y + f * z, g * x + h * y + i * z}
end
