defmodule OrbitalDynamics.Activity.FacetsTest do
  use ExUnit.Case, async: true

  alias OrbitalDynamics.Activity
  alias OrbitalDynamics.Activity.{Facets, PlannedActivitySpec}

  @json_types %{
    number: "number",
    non_neg_number: "number",
    non_neg_integer: "integer",
    unit_interval: "number",
    boolean: "boolean",
    scalar: "string",
    stable_id: "string",
    map: "object"
  }

  test "every facet field the planned_activity spec declares agrees with the facet kind" do
    properties = PlannedActivitySpec.json_schema()["properties"]

    for facet <- Facets.facets(), name <- Facets.fields(facet) do
      {kind, _opts} = Facets.spec(facet, name)

      with %{} = schema <- properties[Atom.to_string(name)],
           expected when is_binary(expected) <- @json_types[kind] do
        assert List.wrap(schema["type"]) -- ["null"] == [expected],
               "#{name}: spec type #{inspect(schema["type"])} vs facet kind #{kind}"

        if kind == :unit_interval do
          assert {schema["minimum"], schema["maximum"]} == {0.0, 1.0}, "#{name} range"
        end
      end
    end
  end

  test "facet fields are declared once and located by canonical name and synonym" do
    names = for facet <- Facets.facets(), name <- Facets.fields(facet), do: name
    assert names == Enum.uniq(names)

    assert Facets.locate(:planned_data_volume_mb) == {:link, :planned_data_volume_mb}
    assert Facets.locate(:planned_volume_mb) == {:link, :planned_data_volume_mb}
    assert Facets.locate(:attitude_mode) == {:thermal_pointing, :pointing_mode}
    assert Facets.locate(:status) == nil

    for {synonym, canonical, _facet} <- Facets.synonyms() do
      refute synonym in names, "#{synonym} must not stay a struct field of #{canonical}"
    end
  end

  test "synonyms collapse into the canonical field for options and maps" do
    from_opts = Activity.coast!(:c1, 0.0, 10.0, planned_volume_mb: 5.0, attitude_mode: :hold)
    assert from_opts.link.planned_data_volume_mb == 5.0
    assert from_opts.thermal_pointing.pointing_mode == :hold
    assert Activity.get(from_opts, :planned_volume_mb) == 5.0
    assert Activity.get(from_opts, :attitude_mode) == :hold

    from_map =
      Activity.from_map!(%{
        "id" => "c2",
        "type" => "coast",
        "start_s" => 0.0,
        "end_s" => 10.0,
        "delivered_data_volume_mb" => "7.5",
        "target_volume_mb" => 3
      })

    assert from_map.link.actual_data_volume_mb == 7.5
    assert from_map.link.required_downlink_mb == 3
  end

  test "get/2 and put/3 address core and facet fields by flat name" do
    activity = Activity.coast!(:c3, 0.0, 10.0, power_margin: 0.5, station_calendar_status: "ok")

    assert Activity.get(activity, :id) == :c3
    assert Activity.get(activity, :power_margin) == 0.5
    assert Activity.get(activity, :station_calendar_status) == "ok"
    assert Activity.get(activity, :product_ids) == []
    assert_raise KeyError, fn -> Activity.get(activity, :not_a_field) end

    updated = Activity.put(activity, :storage_margin, 0.25)
    assert updated.resource.storage_margin == 0.25
    assert Activity.put(updated, :status, :approved).status == :approved
  end

  test "the flat codec round-trips set facet fields and omits empty ones" do
    activity =
      Activity.downlink!(:d1, 10.0, 20.0, :gs_1,
        payload_available: false,
        product_ids: ["p1", "p2"],
        data_rate_mbps: 12.5,
        pointing_status: :nominal,
        collection_id: :col_1
      )

    flat = Activity.to_map(activity)
    assert flat.payload_available == false
    assert flat.product_ids == ["p1", "p2"]
    refute Map.has_key?(flat, :station_calendar_directions)
    refute Map.has_key?(flat, :fuel_margin)

    assert Activity.from_map!(flat) == activity
    assert Activity.from_map!(Activity.to_artifact_map(activity)).link == activity.link
  end

  test "facet validation is derived from the field table" do
    assert_raise ArgumentError, ~r/fuel_margin must be nil or between 0.0 and 1.0/, fn ->
      Activity.coast!(:b1, 0.0, 10.0, fuel_margin: 1.5)
    end

    assert_raise ArgumentError, ~r/payload_available must be nil or a boolean/, fn ->
      Activity.coast!(:b2, 0.0, 10.0, payload_available: "yes")
    end

    assert_raise ArgumentError,
                 ~r/station_calendar_entry_id must be nil or a stable identifier/,
                 fn ->
                   Activity.coast!(:b3, 0.0, 10.0, station_calendar_entry_id: "bad id")
                 end

    assert_raise ArgumentError, ~r/product_ids must be a list of product ids/, fn ->
      Activity.coast!(:b4, 0.0, 10.0, product_ids: [""])
    end

    assert_raise ArgumentError, ~r/resource_provenance must be nil or a map/, fn ->
      Activity.coast!(:b5, 0.0, 10.0, resource_provenance: :nope)
    end
  end
end
