defmodule Orbital.Artifact.Dataset.Reader do
  @moduledoc false
  require Record

  Record.defrecordp(:file_info, Record.extract(:file_info, from_lib: "kernel/include/file.hrl"))

  @sha256_regex ~r/\A[0-9a-f]{64}\z/
  def validate_root(root) do
    root = Path.expand(root)

    case validate_root_directory(root) do
      :ok -> {:ok, root}
      {:error, _reason} = error -> error
    end
  end

  defp validate_root_directory(root) do
    case root_directory_stat(root) do
      {:ok, _stat} -> :ok
      {:error, _reason} = error -> error
    end
  end

  defp root_directory_stat(root) do
    case File.lstat(root) do
      {:ok, %{type: :directory} = stat} ->
        {:ok, stat}

      {:ok, %{type: :symlink}} ->
        {:error, {:invalid_bundle, {:symlink_bundle_root, root}}}

      {:ok, %{type: type}} ->
        {:error, {:invalid_bundle, {:bundle_root_not_directory, type}}}

      {:error, :enoent} ->
        {:error, {:invalid_bundle, :bundle_directory_not_found}}

      {:error, reason} ->
        {:error, {:invalid_bundle, {:bundle_root_error, reason}}}
    end
  end

  def read(
        root,
        path,
        expected_sha256,
        expected_byte_count,
        maximum_byte_count,
        read_seam
      ) do
    with true <- is_nil(expected_sha256) or valid_sha256?(expected_sha256),
         {:ok, file_path, preflight_stat, preflight_components} <-
           preflight_regular_file(
             root,
             path,
             expected_byte_count,
             maximum_byte_count
           ),
         :ok <- invoke_read_seam(read_seam, :after_path_preflight, path),
         {:ok, handle} <- open_raw_binary(file_path, path) do
      try do
        with {:ok, opened_stat} <- handle_stat(handle, path),
             :ok <- validate_regular_file(path, opened_stat),
             :ok <- validate_handle_identity(path, preflight_stat, opened_stat),
             :ok <-
               validate_preflight_size(
                 path,
                 opened_stat.size,
                 expected_byte_count,
                 maximum_byte_count
               ),
             :ok <- invoke_read_seam(read_seam, :after_handle_preflight, path),
             {:ok, bytes} <- read_bounded(handle, path, expected_byte_count),
             {:ok, post_read_handle_stat} <- handle_stat(handle, path),
             :ok <- validate_regular_file(path, post_read_handle_stat),
             :ok <- validate_handle_identity(path, opened_stat, post_read_handle_stat),
             :ok <-
               validate_preflight_size(
                 path,
                 post_read_handle_stat.size,
                 expected_byte_count,
                 maximum_byte_count
               ),
             {:ok, _file_path, post_read_path_stat, post_read_components} <-
               preflight_regular_file(
                 root,
                 path,
                 expected_byte_count,
                 maximum_byte_count
               ),
             :ok <- validate_handle_identity(path, post_read_path_stat, post_read_handle_stat),
             :ok <-
               validate_component_identities(path, preflight_components, post_read_components),
             :ok <- validate_read_bytes(path, bytes, expected_sha256, expected_byte_count) do
          {:ok, bytes}
        end
      after
        :ok = File.close(handle)
      end
    else
      false ->
        {:error, {:invalid_bundle, {:invalid_expected_sha256, path}}}

      {:error, reason} when reason in [:enoent, :eacces, :eisdir] ->
        {:error, {:invalid_bundle, {:file_error, path, reason}}}

      {:error, _reason} = error ->
        error
    end
  end

  defp preflight_regular_file(root, relative_path, expected_size, maximum_size) do
    with :ok <- validate_expected_size(relative_path, expected_size, maximum_size),
         {:ok, root_stat} <- root_directory_stat(root),
         {:ok, path} <- safe_bundle_path(root, relative_path),
         {:ok, stat, component_stats} <- lstat_path_without_symlinks(root, relative_path),
         :ok <- validate_regular_file(relative_path, stat),
         :ok <- validate_preflight_size(relative_path, stat.size, expected_size, maximum_size) do
      component_identities =
        [root_stat | component_stats]
        |> Enum.map(&file_identity/1)

      {:ok, path, stat, component_identities}
    end
  end

  defp safe_bundle_path(root, relative_path) when is_binary(relative_path) do
    expanded = Path.expand(relative_path, root)

    cond do
      Path.type(relative_path) != :relative ->
        {:error, {:invalid_bundle, {:absolute_source_path, relative_path}}}

      expanded == root ->
        {:error, {:invalid_bundle, {:invalid_source_path, relative_path}}}

      not String.starts_with?(expanded, root <> "/") ->
        {:error, {:invalid_bundle, {:source_path_escape, relative_path}}}

      true ->
        {:ok, expanded}
    end
  end

  defp safe_bundle_path(_root, relative_path),
    do: {:error, {:invalid_bundle, {:invalid_source_path, relative_path}}}

  defp lstat_path_without_symlinks(root, relative_path) do
    components = Path.split(relative_path)
    final_index = length(components) - 1

    components
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, root, nil, []}, fn {component, index},
                                                  {:ok, parent, _stat, stats} ->
      path = Path.join(parent, component)

      case File.lstat(path) do
        {:ok, %{type: :symlink}} ->
          relative_component = path |> Path.relative_to(root)
          {:halt, {:error, {:invalid_bundle, {:symlink_path_component, relative_component}}}}

        {:ok, %{type: :directory} = stat} when index < final_index ->
          {:cont, {:ok, path, stat, [stat | stats]}}

        {:ok, stat} when index == final_index ->
          {:cont, {:ok, path, stat, [stat | stats]}}

        {:ok, %{type: type}} ->
          relative_component = path |> Path.relative_to(root)

          {:halt,
           {:error,
            {:invalid_bundle, {:intermediate_component_not_directory, relative_component, type}}}}

        {:error, reason} ->
          relative_component = path |> Path.relative_to(root)
          {:halt, {:error, {:invalid_bundle, {:file_error, relative_component, reason}}}}
      end
    end)
    |> case do
      {:ok, _path, stat, stats} -> {:ok, stat, Enum.reverse(stats)}
      {:error, _reason} = error -> error
    end
  end

  defp validate_regular_file(_relative_path, %{type: :regular}), do: :ok

  defp validate_regular_file(relative_path, %{type: type}),
    do: {:error, {:invalid_bundle, {:not_regular_file, relative_path, type}}}

  defp validate_expected_size(relative_path, expected_size, maximum_size) do
    cond do
      not is_integer(expected_size) or expected_size < 0 ->
        {:error, {:invalid_bundle, {:invalid_expected_byte_count, relative_path, expected_size}}}

      not is_integer(maximum_size) or maximum_size <= 0 ->
        {:error, {:invalid_bundle, {:invalid_maximum_byte_count, relative_path, maximum_size}}}

      expected_size > maximum_size ->
        {:error,
         {:invalid_bundle,
          {:expected_byte_count_exceeds_limit, relative_path, expected_size, maximum_size}}}

      true ->
        :ok
    end
  end

  defp validate_preflight_size(relative_path, actual_size, expected_size, maximum_size) do
    cond do
      actual_size > maximum_size ->
        {:error,
         {:invalid_bundle, {:file_size_exceeds_limit, relative_path, actual_size, maximum_size}}}

      actual_size != expected_size ->
        integrity_error("#{relative_path}.byte_count", expected_size, actual_size)

      true ->
        :ok
    end
  end

  defp open_raw_binary(path, relative_path) do
    case File.open(path, [:read, :binary, :raw]) do
      {:ok, handle} -> {:ok, handle}
      {:error, reason} -> {:error, {:invalid_bundle, {:file_open_error, relative_path, reason}}}
    end
  end

  defp handle_stat(handle, relative_path) do
    case :file.read_file_info(handle, [{:time, :posix}]) do
      {:ok, info} ->
        stat = %{
          type: file_info(info, :type),
          size: file_info(info, :size),
          mode: file_info(info, :mode),
          links: file_info(info, :links),
          major_device: file_info(info, :major_device),
          minor_device: file_info(info, :minor_device),
          inode: file_info(info, :inode),
          uid: file_info(info, :uid),
          gid: file_info(info, :gid)
        }

        if portable_identity?(stat) do
          {:ok, stat}
        else
          {:error, {:invalid_bundle, {:handle_identity_unavailable, relative_path}}}
        end

      {:error, reason} ->
        {:error, {:invalid_bundle, {:handle_stat_error, relative_path, reason}}}
    end
  end

  defp portable_identity?(stat) do
    is_integer(stat.inode) and stat.inode > 0 and is_integer(stat.major_device) and
      stat.type in [:regular, :directory]
  end

  defp validate_handle_identity(relative_path, left, right) do
    left_identity = file_identity(left)
    right_identity = file_identity(right)

    if left_identity == right_identity do
      :ok
    else
      {:error,
       {:invalid_bundle,
        {:handle_identity_mismatch, relative_path, left_identity, right_identity}}}
    end
  end

  defp validate_component_identities(relative_path, before, current) do
    if before == current do
      :ok
    else
      {:error,
       {:invalid_bundle, {:path_components_changed_during_read, relative_path, before, current}}}
    end
  end

  defp read_bounded(handle, relative_path, maximum_byte_count) do
    do_read_bounded(handle, relative_path, maximum_byte_count, [], 0)
  end

  defp do_read_bounded(handle, relative_path, 0, chunks, total) do
    case :file.read(handle, 1) do
      :eof ->
        {:ok, chunks |> Enum.reverse() |> IO.iodata_to_binary()}

      {:ok, _extra_byte} ->
        {:error, {:invalid_bundle, {:file_size_exceeds_limit, relative_path, total + 1, total}}}

      {:error, reason} ->
        {:error, {:invalid_bundle, {:file_read_error, relative_path, reason}}}
    end
  end

  defp do_read_bounded(handle, relative_path, remaining, chunks, total) do
    read_size = min(65_536, remaining)

    case :file.read(handle, read_size) do
      :eof ->
        {:ok, chunks |> Enum.reverse() |> IO.iodata_to_binary()}

      {:ok, bytes} ->
        byte_count = byte_size(bytes)

        do_read_bounded(
          handle,
          relative_path,
          remaining - byte_count,
          [bytes | chunks],
          total + byte_count
        )

      {:error, reason} ->
        {:error, {:invalid_bundle, {:file_read_error, relative_path, reason}}}
    end
  end

  defp validate_read_bytes(relative_path, bytes, expected_sha256, expected_byte_count) do
    actual_byte_count = byte_size(bytes)
    actual_sha256 = sha256(bytes)

    cond do
      actual_byte_count != expected_byte_count ->
        integrity_error("#{relative_path}.byte_count", expected_byte_count, actual_byte_count)

      expected_sha256 != nil and actual_sha256 != expected_sha256 ->
        integrity_error("#{relative_path}.sha256", expected_sha256, actual_sha256)

      true ->
        :ok
    end
  end

  defp invoke_read_seam(nil, _stage, _relative_path), do: :ok

  defp invoke_read_seam(read_seam, stage, relative_path) when is_function(read_seam, 2) do
    try do
      case read_seam.(stage, relative_path) do
        :ok -> :ok
        other -> {:error, {:invalid_bundle, {:read_seam_failed, stage, relative_path, other}}}
      end
    rescue
      error ->
        {:error,
         {:invalid_bundle, {:read_seam_failed, stage, relative_path, Exception.message(error)}}}
    catch
      kind, reason ->
        {:error, {:invalid_bundle, {:read_seam_failed, stage, relative_path, {kind, reason}}}}
    end
  end

  defp invoke_read_seam(_read_seam, stage, relative_path),
    do: {:error, {:invalid_bundle, {:invalid_read_seam, stage, relative_path}}}

  defp file_identity(stat) do
    Map.take(stat, [
      :inode,
      :major_device,
      :minor_device,
      :mode,
      :links,
      :size,
      :type,
      :uid,
      :gid
    ])
  end

  defp valid_sha256?(value), do: is_binary(value) and Regex.match?(@sha256_regex, value)
  defp sha256(bytes), do: :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)

  defp integrity_error(field, expected, observed) do
    {:error, {:bundle_integrity_failed, field, expected, observed}}
  end
end
