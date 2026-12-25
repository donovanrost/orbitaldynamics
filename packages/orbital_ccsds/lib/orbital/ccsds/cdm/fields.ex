defmodule Orbital.Ccsds.Cdm.Fields do
  @moduledoc false
  # Ordered CCSDS table entries: keyword, type, native unit, first version, mandatory.
  @blocks [
    header: [
      {"CLASSIFICATION", :text, nil, 2, false},
      {"CREATION_DATE", :epoch, nil, 1, true},
      {"ORIGINATOR", :text, nil, 1, true},
      {"MESSAGE_FOR", :text, nil, 1, false},
      {"MESSAGE_ID", :text, nil, 1, true}
    ],
    relative: [
      {"CONJUNCTION_ID", :text, nil, 2, false},
      {"TCA", :epoch, nil, 1, true},
      {"MISS_DISTANCE", :number, "m", 1, true},
      {"MAHALANOBIS_DISTANCE", :number, nil, 2, false},
      {"RELATIVE_SPEED", :number, "m/s", 1, false},
      {"RELATIVE_POSITION_R", :number, "m", 1, false},
      {"RELATIVE_POSITION_T", :number, "m", 1, false},
      {"RELATIVE_POSITION_N", :number, "m", 1, false},
      {"RELATIVE_VELOCITY_R", :number, "m/s", 1, false},
      {"RELATIVE_VELOCITY_T", :number, "m/s", 1, false},
      {"RELATIVE_VELOCITY_N", :number, "m/s", 1, false},
      {"APPROACH_ANGLE", :number, "deg", 2, false},
      {"START_SCREEN_PERIOD", :epoch, nil, 1, false},
      {"STOP_SCREEN_PERIOD", :epoch, nil, 1, false},
      {"SCREEN_TYPE", :text, nil, 2, false},
      {"SCREEN_VOLUME_SHAPE", :text, nil, 1, false},
      {"SCREEN_VOLUME_RADIUS", :number, "m", 2, false},
      {"SCREEN_VOLUME_FRAME", :text, nil, 1, false},
      {"SCREEN_VOLUME_X", :number, "m", 1, false},
      {"SCREEN_VOLUME_Y", :number, "m", 1, false},
      {"SCREEN_VOLUME_Z", :number, "m", 1, false},
      {"SCREEN_ENTRY_TIME", :epoch, nil, 1, false},
      {"SCREEN_EXIT_TIME", :epoch, nil, 1, false},
      {"SCREEN_PC_THRESHOLD", :probability, nil, 2, false},
      {"COLLISION_PERCENTILE", :percentiles, nil, 2, false},
      {"COLLISION_PROBABILITY", :probabilities, nil, 1, false},
      {"COLLISION_PROBABILITY_METHOD", :text, nil, 1, false},
      {"COLLISION_MAX_PROBABILITY", :probability, nil, 2, false},
      {"COLLISION_MAX_PC_METHOD", :text, nil, 2, false},
      {"SEFI_COLLISION_PROBABILITY", :probabilities, nil, 2, false},
      {"SEFI_COLLISION_PROBABILITY_METHOD", :text, nil, 2, false},
      {"SEFI_FRAGMENTATION_MODEL", :text, nil, 2, false},
      {"PREVIOUS_MESSAGE_ID", :text, nil, 2, false},
      {"PREVIOUS_MESSAGE_EPOCH", :epoch, nil, 2, false},
      {"NEXT_MESSAGE_EPOCH", :epoch, nil, 2, false}
    ],
    metadata: [
      {"OBJECT", :text, nil, 1, true},
      {"OBJECT_DESIGNATOR", :text, nil, 1, true},
      {"CATALOG_NAME", :text, nil, 1, true},
      {"OBJECT_NAME", :text, nil, 1, true},
      {"INTERNATIONAL_DESIGNATOR", :text, nil, 1, true},
      {"OBJECT_TYPE", :text, nil, 1, false},
      {"OPS_STATUS", :text, nil, 2, false},
      {"OPERATOR_CONTACT_POSITION", :text, nil, 1, false},
      {"OPERATOR_ORGANIZATION", :text, nil, 1, false},
      {"OPERATOR_PHONE", :text, nil, 1, false},
      {"OPERATOR_EMAIL", :text, nil, 1, false},
      {"EPHEMERIS_NAME", :text, nil, 1, true},
      {"ODM_MSG_LINK", :text, nil, 2, false},
      {"ADM_MSG_LINK", :text, nil, 2, false},
      {"OBS_BEFORE_NEXT_MESSAGE", :text, nil, 2, false},
      {"COVARIANCE_METHOD", :text, nil, 1, true},
      {"COVARIANCE_SOURCE", :text, nil, 2, false},
      {"MANEUVERABLE", :text, nil, 1, true},
      {"ORBIT_CENTER", :text, nil, 1, false},
      {"REF_FRAME", :text, nil, 1, true},
      {"ALT_COV_TYPE", :text, nil, 2, false},
      {"ALT_COV_REF_FRAME", :text, nil, 2, false},
      {"GRAVITY_MODEL", :text, nil, 1, false},
      {"ATMOSPHERIC_MODEL", :text, nil, 1, false},
      {"N_BODY_PERTURBATIONS", :text, nil, 1, false},
      {"SOLAR_RAD_PRESSURE", :text, nil, 1, false},
      {"EARTH_TIDES", :text, nil, 1, false},
      {"INTRACK_THRUST", :text, nil, 1, false}
    ],
    od: [
      {"TIME_LASTOB_START", :epoch, nil, 1, false},
      {"TIME_LASTOB_END", :epoch, nil, 1, false},
      {"RECOMMENDED_OD_SPAN", :number, "d", 1, false},
      {"ACTUAL_OD_SPAN", :number, "d", 1, false},
      {"OBS_AVAILABLE", :integer, nil, 1, false},
      {"OBS_USED", :integer, nil, 1, false},
      {"TRACKS_AVAILABLE", :integer, nil, 1, false},
      {"TRACKS_USED", :integer, nil, 1, false},
      {"RESIDUALS_ACCEPTED", :number, "%", 1, false},
      {"WEIGHTED_RMS", :number, nil, 1, false},
      {"OD_EPOCH", :epoch, nil, 2, false},
      {"MIN_MEDIAN_MAX_UPDATE_INTERVAL", :vector3, "d", 2, false}
    ],
    additional: [
      {"AREA_PC", :number, "m**2", 1, false},
      {"AREA_PC_MIN", :number, "m**2", 2, false},
      {"AREA_PC_MAX", :number, "m**2", 2, false},
      {"AREA_DRG", :number, "m**2", 1, false},
      {"AREA_SRP", :number, "m**2", 1, false},
      {"OEB_PARENT_FRAME", :text, nil, 2, false},
      {"OEB_PARENT_FRAME_EPOCH", :epoch, nil, 2, false},
      {"OEB_Q1", :number, nil, 2, false},
      {"OEB_Q2", :number, nil, 2, false},
      {"OEB_Q3", :number, nil, 2, false},
      {"OEB_QC", :number, nil, 2, false},
      {"OEB_MAX", :number, "m", 2, false},
      {"OEB_INT", :number, "m", 2, false},
      {"OEB_MIN", :number, "m", 2, false},
      {"AREA_ALONG_OEB_MAX", :number, "m**2", 2, false},
      {"AREA_ALONG_OEB_INT", :number, "m**2", 2, false},
      {"AREA_ALONG_OEB_MIN", :number, "m**2", 2, false},
      {"RCS", :number, "m**2", 2, false},
      {"RCS_MIN", :number, "m**2", 2, false},
      {"RCS_MAX", :number, "m**2", 2, false},
      {"VM_ABSOLUTE", :number, nil, 2, false},
      {"VM_APPARENT_MIN", :number, nil, 2, false},
      {"VM_APPARENT", :number, nil, 2, false},
      {"VM_APPARENT_MAX", :number, nil, 2, false},
      {"REFLECTANCE", :number, nil, 2, false},
      {"MASS", :number, "kg", 1, false},
      {"HBR", :number, "m", 2, false},
      {"CD_AREA_OVER_MASS", :number, "m**2/kg", 1, false},
      {"CR_AREA_OVER_MASS", :number, "m**2/kg", 1, false},
      {"THRUST_ACCELERATION", :number, "m/s**2", 1, false},
      {"SEDR", :number, "W/kg", 1, false},
      {"MIN_DV", :vector3, "m/s", 2, false},
      {"MAX_DV", :vector3, "m/s", 2, false},
      {"LEAD_TIME_REQD_BEFORE_TCA", :number, "h", 2, false},
      {"APOAPSIS_ALTITUDE", :number, "km", 2, false},
      {"PERIAPSIS_ALTITUDE", :number, "km", 2, false},
      {"INCLINATION", :number, "deg", 2, false},
      {"COV_CONFIDENCE", :number, nil, 2, false},
      {"COV_CONFIDENCE_METHOD", :text, nil, 2, false}
    ],
    state: [
      {"X", :number, "km", 1, true},
      {"Y", :number, "km", 1, true},
      {"Z", :number, "km", 1, true},
      {"X_DOT", :number, "km/s", 1, true},
      {"Y_DOT", :number, "km/s", 1, true},
      {"Z_DOT", :number, "km/s", 1, true}
    ],
    covariance_metadata: [
      {"DENSITY_FORECAST_UNCERTAINTY", :number, nil, 2, false},
      {"CSCALE_FACTOR_MIN", :number, nil, 2, false},
      {"CSCALE_FACTOR", :number, nil, 2, false},
      {"CSCALE_FACTOR_MAX", :number, nil, 2, false},
      {"SCREENING_DATA_SOURCE", :text, nil, 2, false},
      {"DCP_SENSITIVITY_VECTOR_POSITION", :vector3, "m", 2, false},
      {"DCP_SENSITIVITY_VECTOR_VELOCITY", :vector3, "m/s", 2, false}
    ]
  ]
  @state_keys ~w(X Y Z X_DOT Y_DOT Z_DOT)
  @axes [rtn: ~w(R T N RDOT TDOT NDOT DRG SRP THR), xyz: ~w(X Y Z XDOT YDOT ZDOT DRG SRP THR)]
  # Units for position, velocity, area/mass and acceleration parameter products.
  @products {
    {"m**2"},
    {"m**2/s", "m**2/s**2"},
    {"m**3/kg", "m**3/(kg*s)", "m**4/kg**2"},
    {"m**2/s**2", "m**2/s**3", "m**3/(kg*s**2)", "m**2/s**4"}
  }
  @classes {0, 0, 0, 1, 1, 1, 2, 2, 3}
  @matrices (for {block, axes} <- @axes do
               entries =
                 for {row, i} <- Enum.with_index(axes),
                     {col, j} <- Enum.with_index(Enum.take(axes, i + 1)) do
                   unit = elem(elem(@products, elem(@classes, i)), elem(@classes, j))
                   {"C#{row}_#{col}", :number, unit, if(block == :rtn, do: 1, else: 2), i < 6}
                 end

               {block, entries}
             end)
  @ordered Keyword.take(@blocks, [:header, :relative, :metadata, :od, :additional, :state]) ++
             @matrices ++
             [
               sigma: [{"CSIG3EIGVEC3", :vector12, nil, 2, true}],
               covariance_metadata: @blocks[:covariance_metadata]
             ]
  for {block, entries} <- @ordered do
    def keys(unquote(block)), do: unquote(Enum.map(entries, &elem(&1, 0)))
  end

  def state_keys, do: @state_keys

  for version <- [1, 2] do
    version_text = "#{version}.0"

    fields =
      for {{block, entries}, block_rank} <- Enum.with_index(@ordered),
          {{key, kind, unit, first, _}, index} <- Enum.with_index(entries),
          first <= version do
        rank =
          case {version, key} do
            {1, "SCREEN_VOLUME_FRAME"} -> 100 * block_rank + index - 3
            _ -> 100 * block_rank + index
          end

        {key, {block, rank, kind, unit}}
      end

    # An alternate matrix repeats the six final parameter/parameter terms.
    lookup = fields |> Enum.reverse() |> Map.new()
    alternate = for {key, {:xyz, _, _, _} = spec} <- fields, into: %{}, do: {key, spec}

    if version == 2 do
      def lookup(unquote(version_text), key, :xyz),
        do:
          Map.get(unquote(Macro.escape(alternate)), key) ||
            lookup(unquote(version_text), key, nil)
    end

    def lookup(unquote(version_text), key, _), do: Map.get(unquote(Macro.escape(lookup)), key)

    for {block, entries} <- @ordered do
      specs = for {key, {^block, rank, kind, unit}} <- fields, do: {rank, key, kind, unit}
      ordered = for {_, key, kind, unit} <- Enum.sort(specs), do: {key, kind, unit}
      def specs(unquote(version_text), unquote(block)), do: unquote(Macro.escape(ordered))
      required = for {key, _, _, first, true} <- entries, first <= version, do: key
      def required(unquote(version_text), unquote(block)), do: unquote(required)
    end
  end
end
