defmodule Orbital.Conjunction.Screening.Sort do
  @moduledoc false

  # Only private, process-generated terms enter the external sorter.
  def sort(rows, nil), do: Enum.sort(rows)

  def sort(rows, ctx) do
    {sorted, _} = capture(ctx, fn acc, emit -> {Enum.reduce(rows, acc, emit), nil} end)
    sorted
  end

  def capture(nil, fun) do
    {rows, info} = fun.([], fn row, rows -> [row | rows] end)
    {Enum.sort(rows), info}
  end

  def capture(ctx, fun) do
    input = path(ctx)
    output = path(ctx)

    {_, info} =
      File.open!(input, [:write, :raw, :binary, :delayed_write], fn f ->
        fun.(f, fn row, f ->
          data = :erlang.term_to_binary(row)
          :ok = :file.write(f, [<<byte_size(data)::32>>, data])
          f
        end)
      end)

    :ok =
      :file_sorter.sort([String.to_charlist(input)], String.to_charlist(output),
        size: ctx.budget,
        no_files: 8,
        tmpdir: String.to_charlist(ctx.dir)
      )

    File.rm!(input)

    stream =
      Stream.resource(
        fn -> File.open!(output, [:read, :raw, :binary, :read_ahead]) end,
        fn f ->
          case :file.read(f, 4) do
            :eof ->
              {:halt, f}

            {:ok, <<size::32>>} ->
              {:ok, bytes} = :file.read(f, size)
              {[:erlang.binary_to_term(bytes)], f}
          end
        end,
        &File.close/1
      )

    {stream, info}
  end

  def path(ctx), do: Path.join(ctx.dir, Integer.to_string(System.unique_integer([:positive])))

  # Fold contiguous groups without collecting their elements.
  def groups(rows, key, init, step, finish) do
    Stream.transform(
      rows,
      fn -> nil end,
      fn row, acc ->
        k = key.(row)

        case acc do
          nil -> {[], {k, init.(row)}}
          {^k, a} -> {[], {k, step.(row, a)}}
          {_, a} -> {[finish.(a)], {k, init.(row)}}
        end
      end,
      fn
        nil -> {[], nil}
        {_, a} -> {[finish.(a)], nil}
      end,
      fn _ -> :ok end
    )
  end
end
