defmodule Orbital.Astro.Environment.Ephemeris.DAF do
  @moduledoc false
  @chunk 65_536
  @ftp <<"FTPSTR:\r:\n:\r\n:\r", 0, ":", 129, ":", 16, 206, ":ENDFTP">>

  defstruct [:source, :size, :sha256, :chunks, :order, :name, :segments, :directory, :label]

  def load(source, opts, format \\ :spk) do
    {word, dimensions} =
      case format do
        :spk -> {"DAF/SPK ", 6}
        :pck -> {"DAF/PCK ", 5}
      end

    opened(source, fn reader, _size ->
      {size, sha, chunks} = digest(reader, 0, :crypto.hash_init(:sha256), [])
      expected = Keyword.get(opts, :expect_sha256)
      if expected && expected != sha, do: fail({:kernel_digest_mismatch, :file})

      kernel = %__MODULE__{
        source: source,
        size: size,
        sha256: sha,
        chunks: chunks,
        label: opts[:label]
      }

      verified(kernel, reader, fn read ->
        check(size >= 3072 and rem(size, 8) == 0, :size)
        header = read.(0, 1024)
        check(binary_part(header, 0, 8) == word, :id_word)
        ftp = binary_part(header, 699, byte_size(@ftp))
        check(ftp in [@ftp, <<0::size(byte_size(@ftp) * 8)>>], :ftp)

        order =
          case binary_part(header, 88, 8) do
            "LTL-IEEE" -> :little
            "BIG-IEEE" -> :big
            _ -> malformed(:byte_order)
          end

        [nd, ni] = ints(binary_part(header, 8, 8), order)
        check({nd, ni} == {2, dimensions}, :dimensions)
        [first, last, free] = ints(binary_part(header, 76, 12), order)
        check(free >= 1 and free <= div(size, 8) + 1, :free_address)
        {segments, directory} = summaries(read, first, last, 0, order, format, free, [], [])
        # A summary and its following name record cannot overlap array data.
        for s <- segments do
          check(s.first > (first - 1) * 128, :reserved_address)

          check(
            Enum.all?(directory, fn offset ->
              s.last <= div(offset, 8) or s.first > div(offset, 8) + 256
            end),
            :metadata_address
          )
        end

        name = binary_part(header, 16, 60) |> String.trim_trailing()
        check(String.valid?(name), :file_name)

        {:ok,
         %{kernel | order: order, name: name, segments: segments, directory: [0 | directory]}}
      end)
    end)
  end

  def with_records(%__MODULE__{} = kernel, fun) do
    opened(kernel.source, fn reader, size ->
      if size != kernel.size, do: fail({:kernel_digest_mismatch, :size})

      verified(kernel, reader, fn read ->
        Enum.each(kernel.directory, &read.(&1, 1024))
        fun.(read)
      end)
    end)
  end

  defp summaries(read, rec, last, prev, order, format, free, acc, offsets) do
    offset = (rec - 1) * 1024
    check(rec >= 2 and offset not in offsets, :summary_link)
    block = read.(offset, 1024)
    [next, back, count] = floats(binary_part(block, 0, 24), order)

    check(
      back == prev and next == trunc(next) and count == trunc(count) and count >= 0 and
        count <= 25,
      :summary_control
    )

    entries =
      for <<descriptor::binary-size(40) <- binary_part(block, 24, trunc(count) * 40)>> do
        <<times::binary-size(16), ids::binary>> = descriptor
        [lo, hi] = floats(times, order)

        [target, center, frame, type, first, final] =
          case {format, ints(ids, order)} do
            {:spk, fields} ->
              fields

            {:pck, [class, base, type, start, stop, _padding]} ->
              [class, nil, base, type, start, stop]
          end

        check(lo <= hi and first >= 1 and final >= first and final < free, :descriptor)

        %{
          lo: lo,
          hi: hi,
          target: target,
          center: center,
          frame: frame,
          type: type,
          first: first,
          last: final
        }
      end

    acc = Enum.reverse(entries, acc)
    offsets = [offset | offsets]

    if next == 0 do
      check(rec == last, :last_summary)
      {acc, offsets}
    else
      summaries(read, trunc(next), last, rec, order, format, free, acc, offsets)
    end
  end

  defp digest(reader, offset, hash, chunks) do
    case reader.(offset, @chunk) do
      <<>> ->
        {offset, :crypto.hash_final(hash) |> Base.encode16(case: :lower),
         chunks |> Enum.reverse() |> List.to_tuple()}

      bytes ->
        digest(reader, offset + byte_size(bytes), :crypto.hash_update(hash, bytes), [
          :crypto.hash(:sha256, bytes) | chunks
        ])
    end
  end

  defp opened({:binary, bytes}, fun) when is_binary(bytes) do
    fun.(
      fn offset, n -> binary_part(bytes, offset, min(n, byte_size(bytes) - offset)) end,
      byte_size(bytes)
    )
  rescue
    ArithmeticError -> {:error, {:malformed_daf, :numeric_range}}
  catch
    {:daf_error, reason} -> {:error, reason}
  end

  defp opened(path, fun) when is_binary(path) do
    case File.open(path, [:read, :raw, :binary], fn fd ->
           {:ok, size} = :file.position(fd, :eof)

           fun.(
             fn offset, n ->
               case :file.pread(fd, offset, n) do
                 {:ok, data} -> data
                 :eof -> <<>>
                 {:error, reason} -> fail({:kernel_io, reason})
               end
             end,
             size
           )
         end) do
      {:ok, result} -> result
      {:error, reason} -> {:error, {:kernel_io, reason}}
    end
  rescue
    ArithmeticError -> {:error, {:malformed_daf, :numeric_range}}
  catch
    {:daf_error, reason} -> {:error, reason}
  end

  defp opened(_, _), do: {:error, :invalid_kernel_source}

  defp verified(kernel, reader, fun) do
    cache = :ets.new(:verified_chunks, [:private])

    try do
      fun.(fn offset, length ->
        check(offset >= 0 and length > 0 and offset + length <= kernel.size, :address)
        first = div(offset, @chunk)
        last = div(offset + length - 1, @chunk)

        for i <- first..last, into: <<>> do
          bytes =
            case :ets.lookup(cache, i) do
              [{_, bytes}] ->
                bytes

              [] ->
                bytes = reader.(i * @chunk, @chunk)

                if :crypto.hash(:sha256, bytes) != elem(kernel.chunks, i),
                  do: fail({:kernel_digest_mismatch, i})

                :ets.insert(cache, {i, bytes})
                bytes
            end

          start = max(offset - i * @chunk, 0)
          stop = min(offset + length - i * @chunk, byte_size(bytes))
          binary_part(bytes, start, stop - start)
        end
      end)
    after
      :ets.delete(cache)
    end
  end

  def floats(bytes, order) do
    values =
      case order do
        :little -> for <<x::little-float-64 <- bytes>>, do: x
        :big -> for <<x::big-float-64 <- bytes>>, do: x
      end

    check(length(values) * 8 == byte_size(bytes), :nonfinite_word)
    values
  end

  defp ints(bytes, :little), do: for(<<x::little-signed-32 <- bytes>>, do: x)
  defp ints(bytes, :big), do: for(<<x::big-signed-32 <- bytes>>, do: x)
  def check(true, _), do: :ok
  def check(false, detail), do: malformed(detail)
  defp malformed(detail), do: fail({:malformed_daf, detail})
  def fail(reason), do: throw({:daf_error, reason})
end
