defmodule Orbital.ManeuverDesign.Linear do
  @moduledoc false
  alias Orbital.Foundation.Matrix, as: M

  # Column-pivoted modified Gram-Schmidt with reorthogonalization. For a
  # wide matrix factor its transpose: x = Q (Rᵀ)⁻¹ Pᵀ b is minimum norm.
  def step(a, b) do
    wide = length(hd(a)) > length(a)
    cols = if wide, do: a, else: M.transpose(a)
    indexed = Enum.with_index(cols)
    floor = Enum.max_by(cols, &norm/1) |> norm() |> Kernel.*(1.0e-12)

    case factor(indexed, [], [], [], floor) do
      {:error, rank, remaining} ->
        {:error, rank, if(wide, do: :rows, else: remaining)}

      {q, r, order} ->
        {smallest, largest} = r |> M.diag() |> Enum.min_max()
        ratio = smallest / largest

        if wide do
          y = M.forward(M.pack(M.transpose(r)), Enum.map(order, &Enum.at(b, &1)))
          {:ok, M.mv(M.transpose(q), y), length(q), ratio}
        else
          permuted = upper(r, M.mv(q, b))
          x = Enum.zip(order, permuted) |> Enum.sort() |> Enum.map(&elem(&1, 1))
          {:ok, x, length(q), ratio}
        end
    end
  end

  defp factor([], q, rows, order, _),
    do:
      {Enum.reverse(q),
       Enum.map(Enum.reverse(rows), fn row ->
         Enum.map(Enum.reverse(order), &Map.fetch!(row, &1))
       end), Enum.reverse(order)}

  defp factor(cols, q, rows, order, floor) do
    {v, i} = Enum.max_by(cols, fn {c, _} -> norm(c) end)
    d = norm(v)

    if d <= floor do
      {:error, length(q), Enum.map(cols, &elem(&1, 1))}
    else
      u = Enum.map(v, &(&1 / d))

      {rest, row} =
        cols
        |> List.keydelete(i, 1)
        |> Enum.map_reduce(%{i => d}, fn {c, j}, row ->
          s = M.dot(c, u)
          w = axpy(c, u, -s)
          t = M.dot(w, u)
          {{axpy(w, u, -t), j}, Map.put(row, j, s + t)}
        end)

      row = Enum.reduce(order, row, &Map.put(&2, &1, 0.0))
      factor(rest, [u | q], [row | rows], [i | order], floor)
    end
  end

  defp upper(rows, b) do
    Enum.zip(rows, b)
    |> Enum.reverse()
    |> Enum.reduce([], fn {row, rhs}, sol ->
      [pivot | tail] = Enum.drop(row, length(row) - length(sol) - 1)
      [(rhs - M.dot(tail, sol)) / pivot | sol]
    end)
  end

  defp norm(v), do: :math.sqrt(M.dot(v, v))
  defp axpy(x, y, s), do: Enum.zip_with(x, y, &(&1 + s * &2))
end
