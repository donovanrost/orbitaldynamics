defmodule Orbital.Artifact.Dataset.BundleTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Artifact.Dataset.Bundle
  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    File.mkdir!(Path.join(dir, "data"))
    File.write!(Path.join(dir, "data/vector"), "abc")

    fields = %{
      "kind" => "example",
      "version" => "1",
      "source" => "example",
      "provenance" => %{
        "licence" => %{"attribution" => "example", "texts" => [], "redistribution" => "unclear"},
        "generator" => %{"tools" => [%{"name" => "example"}], "entries" => [], "inputs" => []}
      }
    }

    d = Dataset.collection!(fields, [{"data/vector", "abc"}])

    descriptor =
      Dataset.to_map(d) |> Map.put("members", [Map.put(hd(d.members), "role", "reference")])

    bytes = JSON.encode!(descriptor)
    File.write!(Path.join(dir, "dataset.json"), bytes)
    pin = %{dataset: Bundle.reference(d), sha256: Encoding.sha256_hex(bytes)}
    %{dir: dir, pin: pin, bytes: bytes}
  end

  test "check reports regeneration drift without rewriting the descriptor", %{
    dir: dir,
    bytes: bytes
  } do
    check = fn -> Mix.Tasks.Orbital.Dataset.Seal.run(["--check", dir]) end
    assert :ok = check.()
    File.write!(Path.join(dir, "data/vector"), "xyz")
    File.write!(Path.join(dir, ".extra"), "")
    error = assert_raise Mix.Error, check
    assert error.message =~ "data/vector"
    assert error.message =~ ".extra"
    File.rm!(Path.join(dir, "data/vector"))
    assert_raise Mix.Error, ~r/missing_member.*data\/vector/, check
    assert File.read!(Path.join(dir, "dataset.json")) == bytes
  end

  test "read exact bytes and compare independent pins", %{dir: dir, pin: pin, bytes: bytes} do
    b = Bundle.load!(dir, pin)
    assert b.members == %{"data/vector" => "abc"}

    assert {:error, {:version_mismatch, _, _, _}} =
             Bundle.verify_ref(b, %{pin.dataset | "version" => "2"})

    assert {:error, {:digest_mismatch, _, _, _}} =
             Bundle.verify_ref(b, %{
               pin.dataset
               | "ref" => "example@sha256:" <> String.duplicate("0", 64)
             })

    File.write!(Path.join(dir, "dataset.json"), bytes <> " ")

    assert {:error, {_, {:bundle_integrity_failed, "dataset.json.sha256", _, _}}} =
             Bundle.load(dir, pin)
  end

  for {name, change, reason} <- [
        {"changed byte", :change, "data/vector.sha256"},
        {"extra hidden file", :extra, ".extra"},
        {"missing", :missing, "data/vector"},
        {"renamed", :rename, "data/vector"},
        {"file swap", :file_swap, "handle_identity_mismatch"},
        {"parent swap", :parent_swap, "symlink_path_component"},
        {"growth", :growth, "file_size_exceeds_limit"}
      ] do
    test name, %{dir: dir, pin: pin} do
      assert {:error, reason} = tamper(dir, pin, unquote(change))
      assert inspect(reason) =~ unquote(reason)
    end
  end

  defp tamper(dir, pin, action) do
    path = Path.join(dir, "data/vector")

    case action do
      :change -> File.write!(path, "xyz")
      :extra -> File.write!(Path.join(dir, ".extra"), "")
      :missing -> File.rm!(path)
      :rename -> File.rename!(path, path <> "2")
      _ -> :ok
    end

    seam = fn stage, member ->
      case {action, stage, member} do
        {:file_swap, :after_path_preflight, "data/vector"} ->
          File.rename!(path, path <> "2")
          File.write!(path, "abc")

        {:parent_swap, :after_handle_preflight, "data/vector"} ->
          parent = Path.dirname(path)
          File.rename!(parent, parent <> "2")
          File.ln_s!(parent <> "2", parent)

        {:growth, :after_handle_preflight, "data/vector"} ->
          File.write!(path, "x", [:append])

        _ ->
          :ok
      end
    end

    Bundle.load(dir, pin, read_seam: seam)
  end

  test "strict decoding and limits", %{dir: dir, pin: pin} do
    assert {:error, {:duplicate_json_key, "a"}} = Bundle.decode_json_strict(~s({"a":1,"a":2}))
    File.write!(Path.join(dir, "dataset.json"), :binary.copy("x", 1_048_577))

    assert {:error, {_, {:invalid_bundle, {:expected_byte_count_exceeds_limit, _, _, _}}}} =
             Bundle.load(dir, pin)
  end

  test "sealing preserves the inventory and requires reviewed role and input declarations", %{
    dir: dir,
    pin: pin,
    bytes: bytes
  } do
    assert Bundle.seal!(dir).dataset == pin.dataset
    File.write!(Path.join(dir, "data/vector"), "new vector")
    updated = Bundle.seal!(dir)
    assert updated.dataset != pin.dataset
    assert Bundle.load!(dir, updated).members["data/vector"] == "new vector"

    for invalid <- [
          put_in(JSON.decode!(bytes), ["provenance", "generator", "entries"], ["data/vector"]),
          put_in(JSON.decode!(bytes), ["provenance", "generator", "tools"], [
            %{"name" => "tool", "unexpected" => 1}
          ]),
          put_in(JSON.decode!(bytes), ["provenance", "licence", "texts"], ["missing"]),
          update_in(JSON.decode!(bytes), ["members"], fn [m] -> [Map.delete(m, "role")] end)
        ] do
      raw = JSON.encode!(invalid)
      File.write!(Path.join(dir, "dataset.json"), raw)
      assert {:error, {_, reason}} = Bundle.load(dir, %{pin | sha256: Encoding.sha256_hex(raw)})

      assert reason in [:invalid_generator_entries, :invalid_licence_texts, :missing_role] or
               match?({:invalid_descriptor, _}, reason)
    end
  end
end
