defmodule Orbital.Components.CatalogLayerTest do
  use ExUnit.Case, async: true
  import ExUnit.CaptureIO
  alias Orbital.Artifact.Encoding
  alias Orbital.Components.{Catalog, Record}
  alias Mix.Tasks.Orbital.Components.Validate

  @decl %{"id" => "team", "namespaces" => ["sample"]}
  @record "records/battery.json"
  @binding "bindings/battery.json"
  setup_all do
    root = Application.app_dir(:orbital_components, "priv/examples/team_catalog")
    files = Map.new([@record, @binding], &{&1, File.read!(Path.join(root, &1))})

    %{
      files: files,
      record: Catalog.decode!(files[@record]),
      binding: Catalog.decode!(files[@binding]),
      builtin: Catalog.builtin()
    }
  end

  defp json(term), do: IO.iodata_to_binary(:json.encode(term))

  defp invalid(files, path, decl \\ @decl) do
    assert {:error, issues} = Catalog.layer(files, decl)

    assert Enum.any?(
             issues,
             &match?(%{"layer" => _, "file" => _, "path" => ^path, "message" => _}, &1)
           )
  end

  test "checks document delivery separately from curation", ctx do
    doc = "documents/battery_sheet.pdf"

    record =
      put_in(ctx.record, ["documents", "battery_sheet", "sha256"], Encoding.sha256_hex("test"))

    for {r, extra, status} <- [
          {ctx.record, %{}, "unpinned"},
          {record, %{}, "not_supplied"},
          {record, %{doc => "test"}, "verified"}
        ] do
      {:ok, layer} = Catalog.layer(Map.put(extra, @record, json(r)), @decl)
      {:ok, s} = Catalog.compose([layer])

      assert s.record_origins[{"sample.battery", "1"}]["documents"] == %{
               "battery_sheet" => status,
               "acceptance_test" => "not_supplied"
             }

      assert s.record_origins[{"sample.battery", "1"}]["curation"] == "unreviewed"
    end

    for r <- [ctx.record, record],
        do: invalid(%{@record => json(r), doc => "other"}, "$.documents.battery_sheet.sha256")

    invalid(%{@record => json(record), "documents/unused.pdf" => ""}, "$")
    invalid(%{doc => "", "documents/battery_sheet.md" => ""}, "$")
  end

  test "rejects malformed and oversized snapshots with located issues", ctx do
    for bad <- [
          <<255>>,
          "[]",
          "{}",
          "{}{}",
          ~s({"nested":{"x":1,"x":2}}),
          String.duplicate(" ", 1_048_577)
        ] do
      assert {:error, [%{"file" => @record, "layer" => "team", "path" => _} | _]} =
               Catalog.layer(%{@record => bad}, @decl)
    end

    invalid(%{"../outside" => ""}, "$")
    invalid(Map.new(1..10_001, &{"records/#{&1}.json", ""}), "$")
    chunk = :binary.copy(<<0>>, 64 * 1024 * 1024)
    invalid(%{"documents/a.pdf" => chunk, "documents/b.pdf" => chunk, @record => "{}"}, "$")
    invalid(%{"documents/a.pdf" => chunk <> "x"}, "$")
    invalid(ctx.files, "$.id", %{@decl | "id" => "builtin"})
    invalid(ctx.files, "$.namespaces", %{@decl | "namespaces" => ["example"]})
    invalid(ctx.files, "$.id", %{@decl | "namespaces" => ["other"]})
    invalid(Map.put(ctx.files, "records/duplicate.json", ctx.files[@record]), "$.record_revision")
    assert {:error, issues} = Catalog.layer(%{@record => "[", @binding => "]"}, @decl)
    assert Enum.sort(Enum.map(issues, & &1["file"])) == [@binding, @record]
  end

  test "composition checks namespace ownership, direction and exact component pins", ctx do
    {:ok, team} = Catalog.layer(ctx.files, @decl)
    {:ok, other} = Catalog.layer(ctx.files, %{@decl | "id" => "other"})
    assert {:error, [%{"path" => "$.namespaces"}]} = Catalog.compose([team, other])
    assert {:error, [%{"path" => "$.id"}]} = Catalog.compose([team, team])
    builtin = Catalog.binding(Catalog.snapshot!(), "example.battery_binding", "1")
    custom = Map.put(builtin, "id", "sample.custom")
    {:ok, binding_layer} = Catalog.layer(%{@binding => json(custom)}, @decl)

    assert {:error, [%{"file" => @binding, "path" => "$.component"}]} =
             Catalog.compose([binding_layer, ctx.builtin])

    assert {:ok, _} = Catalog.compose([ctx.builtin, binding_layer])
    stale = put_in(ctx.binding, ["component", "sha256"], String.duplicate("0", 64))
    {:ok, layer} = Catalog.layer(Map.put(ctx.files, @binding, json(stale)), @decl)

    assert {:error, [%{"file" => @binding, "path" => "$.component.sha256"}]} =
             Catalog.compose([layer])

    {:ok, public} = Catalog.layer(ctx.files, Map.put(@decl, "distribution", "public"))
    {:ok, a} = Catalog.compose([ctx.builtin, team])
    {:ok, b} = Catalog.compose([team, ctx.builtin])
    {:ok, c} = Catalog.compose([ctx.builtin, public])
    assert length(Enum.uniq([a.dataset.sha256, b.dataset.sha256, c.dataset.sha256])) == 3
    assert length(a.dataset.members) == 2
  end

  @tag :tmp_dir
  test "authoring command prints canonical pins and fails on invalid input and symlinks", ctx do
    dir = ctx.tmp_dir

    for {file, bytes} <- ctx.files do
      path = Path.join(dir, file)
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, bytes)
    end

    run = fn dir -> Validate.run([dir, "--layer", "team", "--namespace", "sample"]) end
    assert capture_io(fn -> run.(dir) end) =~ "sample.battery 1 #{Record.digest(ctx.record)}"
    File.write!(Path.join(dir, @binding), "{")
    assert capture_io(:stderr, fn -> assert_raise Mix.Error, fn -> run.(dir) end end) =~ @binding
    File.write!(Path.join(dir, @binding), ctx.files[@binding])
    File.write!(Path.join(dir, ".DS_Store"), "ignored")
    link = dir <> "-alias"
    File.ln_s!(Path.dirname(dir), link)
    on_exit(fn -> File.rm!(link) end)
    assert capture_io(fn -> run.(Path.join(link, Path.basename(dir))) end) =~ "Validated"
    inside = Path.join(dir, "records/linked.json")
    File.ln_s!(Path.join(dir, @record), inside)
    assert_raise Mix.Error, fn -> run.(dir) end
    assert_raise Mix.Error, fn -> run.(link) end
  end

  test "a caller cannot construct a layer claiming the shipped identity", ctx do
    {:ok, layer} = Catalog.layer(ctx.files, @decl)

    for decl <- [%{@decl | "id" => "builtin"}, %{@decl | "namespaces" => ["example"]}],
        prefix <- [[], [Catalog.builtin()]] do
      forged = %{layer | declaration: decl, dataset: Catalog.dataset()}
      assert {:error, [_ | _]} = Catalog.compose(prefix ++ [forged])
    end
  end
end
