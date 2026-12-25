defmodule Orbital.Ccsds.AdmReferenceTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds.{Aem, Apm, ParseError}
  alias Orbital.Foundation.{Quaternion, Vector3}
  @root Path.join(__DIR__, "fixtures/adm")
  @refs @root |> Path.join("orekit/conventions.json") |> File.read!() |> JSON.decode!()
  @rejected %{
    "v1-apm2.kvn" => "CCSDS_INVALID_FRAME",
    "v1-apm3.kvn" => "CCSDS_INVALID_FRAME",
    "v2-apm2.kvn" => "CCSDS_INVALID_FRAME",
    "v2-apm3.kvn" => "CCSDS_UNEXPECTED_KEYWORD"
  }

  test "Orekit reads all three constituents of the complete published collection" do
    assert @refs["g12.xml"] == %{"members" => 3}

    assert {:ok, %Orbital.Ccsds.Ndm{messages: [%Apm{}, %Aem{}, %Orbital.Ccsds.Acm{}]}} =
             Orbital.Ccsds.decode_ndm(File.read!(Path.join(@root, "g12.xml")))
  end

  for name <- Map.keys(@refs) -- ["g12.xml"] do
    @name name
    test "Orekit attitude conventions for #{name}" do
      reference = @refs[@name]
      message = source(@name)

      case {@rejected[@name], message} do
        {error, _} when is_binary(error) ->
          assert reference == %{"parser_error" => error}

        {nil, %Aem{segments: segments}} ->
          assert length(segments) == length(reference)

          for {s, oracle} <- Enum.zip(segments, reference) do
            assert length(s.samples) == length(oracle)

            for {row, expected} <- Enum.zip(s.samples, oracle) do
              {:ok, view} = view_row(s, row)
              [{_, q, r}] = view.samples
              check_attitude(q, r, view, view.frame_a_class == :spacecraft_body, expected)
            end
          end

        {nil, %Apm{segments: [s]}} ->
          {:ok, view} = Apm.attitude(s)
          check_blocks(view.blocks, reference)
      end
    end
  end

  defp read!(name) do
    {:ok, msg} = Orbital.Ccsds.decode(File.read!(Path.join(@root, name)))
    msg
  end

  defp source("g12-" <> family) do
    bytes = File.read!(Path.join(@root, "g12.xml"))
    {:ok, %Orbital.Ccsds.Ndm{messages: [a, b, _]}} = Orbital.Ccsds.decode_ndm(bytes)
    if family == "apm.xml", do: a, else: b
  end

  defp source("g3-" <> part) do
    msg = read!("v2-apm3.kvn")
    [s] = msg.segments

    blocks =
      case part do
        "quat0.kvn" -> [hd(s.blocks)]
        "quat1.kvn" -> [Enum.at(s.blocks, 1)]
        "remaining.kvn" -> tl(s.blocks)
      end

    %{msg | segments: [%{s | blocks: blocks}]}
  end

  defp source("aem-" <> _ = name), do: read!("conventions/" <> name)
  defp source("apm-" <> _ = name), do: read!("conventions/" <> name)
  defp source(name), do: read!(name)

  defp view_row(s, row) do
    case Aem.attitude(%{s | samples: [row]}) do
      {:error, %ParseError{reason: :invalid_norm}} ->
        # Several printed ephemeris quaternions exceed the view's norm tolerance.
        # Orekit normalizes those rows; compare the direction after the same explicit repair.
        [epoch | values] = Tuple.to_list(row)
        norm = :math.sqrt(Enum.sum(Enum.map(values, &(&1 * &1))))
        assert abs(norm - 1) > 0.001
        assert s.metadata["ATTITUDE_TYPE"] == "QUATERNION"
        Aem.attitude(%{s | samples: [List.to_tuple([epoch | Enum.map(values, &(&1 / norm))])]})

      result ->
        result
    end
  end

  defp check_blocks(blocks, ref) do
    maneuvers =
      for b <- blocks, b.type == "MAN" do
        for {k, v} <- b.fields, String.starts_with?(k, "MAN_TOR_"), do: v
      end

    assert maneuvers == ref["MAN"]

    for b <- blocks do
      case b do
        %{type: "ANGVEL", rate: {:reported, _, w}} ->
          vector(w, ref["ANGVEL"], 5.0e-15)

        %{type: "INERTIA", fields: fields} ->
          [xx, yy, zz, xy, xz, yz] = for {_, v} <- fields, is_number(v), do: v
          assert [[xx, xy, xz], [xy, yy, yz], [xz, yz, zz]] == ref["INERTIA"]

        %{type: "MAN"} ->
          :ok

        %{q_b_to_a: q} ->
          if rates = ref["euler_rates_rad_s"] do
            if b.type == "EULER" do
              raw =
                for {k, v} <- b.block.fields,
                    String.ends_with?(k, "_RATE") or String.ends_with?(k, "_DOT"),
                    do: v * :math.pi() / 180

              vector(List.to_tuple(raw), rates, 5.0e-15)
            end
          end

          if q do
            # The quaternion and Euler APM accessors double-invert a body-A attitude.
            swapped = b.type == "SPIN" and b.frame_a_class == :spacecraft_body
            check_attitude(q, b.rate, b, swapped, Map.fetch!(ref, b.type))
          else
            assert b.rate == :ambiguous
          end
      end
    end
  end

  defp check_attitude(q, rate, view, swapped, ref) do
    transform = if swapped, do: q, else: Quaternion.inverse(q)

    for {axis, basis} <- Enum.zip([{1, 0, 0}, {0, 1, 0}, {0, 0, 1}], ref["basis"]),
        do: vector(Quaternion.rotate(transform, axis), basis, 5.0e-15)

    case rate do
      {:reported, frame, w} when swapped and frame == view.frame_b ->
        # With the body in A, Orekit's v2 AEM reader ignores ANGVEL_FRAME and treats w as already in A.
        assert frame != view.frame_a
        vector(Vector3.scale(w, -1), ref["omega_deg_s"], 5.0e-15)
        refute Vector3.norm(Vector3.subtract(w, Quaternion.rotate(q, w))) < 1.0e-6

      {_, frame, w} ->
        in_a = if frame == view.frame_a, do: w, else: Quaternion.rotate(q, w)
        body = if swapped, do: Vector3.scale(in_a, -1), else: Quaternion.rotate(transform, in_a)
        vector(body, ref["omega_deg_s"], 1.0e-13)

      _ ->
        assert rate in [:unavailable, :ambiguous]
    end
  end

  defp vector(v, w, tol) do
    for {a, b} <- Enum.zip(Tuple.to_list(v), w), do: assert_in_delta(a, b, tol)
  end
end
