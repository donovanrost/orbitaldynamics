defmodule Orbital.Link.Transmission.Component do
  @moduledoc "Maps resolved scalar radio facts to a sourced transmission declaration."

  @fields [
    {"low_clock_hz", "Hz", "Low symbol clock, one channel symbol per cycle."},
    {"high_clock_hz", "Hz", "High symbol clock, one channel symbol per cycle."},
    {"net_bits_per_symbol", "1", "Net information bits per transmitted symbol after framing."},
    {"roll_off", "1", "Square-root raised cosine roll-off factor."},
    {"required_es_n0_db", "dB",
     "Required symbol-energy ratio at the declared packet error target."},
    {"packet_error_probability", "1", "Target packet error probability."},
    {"implementation_loss_db", "dB", "Receiver implementation allowance."},
    {"modulation_loss_db", "dB", "Loss of transmitted power available to the data."}
  ]

  @doc "Build a QPSK declaration from an exact resolved parameter map and its source locator."
  def mode("qpsk_two_clocks_v1", params, mode_id, source) do
    Map.take(params, ~w(net_bits_per_symbol roll_off implementation_loss_db modulation_loss_db))
    |> Map.merge(%{
      "id" => mode_id,
      "source" => source,
      "symbol_rates_sps" => [
        Map.fetch!(params, "low_clock_hz"),
        Map.fetch!(params, "high_clock_hz")
      ],
      "threshold" => %{
        "basis" => "es_n0",
        "value_db" => Map.fetch!(params, "required_es_n0_db"),
        "target" => %{
          "metric" => "per",
          "probability" => Map.fetch!(params, "packet_error_probability")
        }
      }
    })
  end

  @doc "Scalar model inputs and omitted effects for a component fidelity report."
  def fidelity_declarations do
    [
      %{
        "schema_contract" => "model_fidelity_declaration.v1",
        "model" => %{"id" => "link.transmission", "variant" => "qpsk_two_clocks_v1"},
        "component_kinds" => ["radio"],
        "binding_parameters" =>
          Map.new(@fields, fn {key, unit, desc} ->
            {key, %{"property" => key, "unit" => unit, "description" => desc, "required" => true}}
          end),
        "not_represented" => [
          %{
            "id" => "decoder_curve",
            "properties" => ["packet_error_curve"],
            "conditions" => [],
            "description" => "The mode carries one receiver performance point."
          }
        ],
        "out_of_scope" => [
          %{
            "id" => "receiver_effects",
            "properties" => ~w(phase_noise doppler synchronization),
            "conditions" => [],
            "description" => "Receiver effects enter through one declared implementation loss."
          },
          %{
            "id" => "spectrum",
            "properties" => ~w(non_srrc_spectrum spectral_mask),
            "conditions" => [],
            "description" => "The bandwidth calculation covers the nominal SRRC spectrum."
          },
          %{
            "id" => "rate_settings",
            "properties" => ~w(other_clocks adaptive_modcod),
            "conditions" => [],
            "description" =>
              "The radio exposes two bound clocks for one modulation and coding scheme."
          }
        ]
      }
    ]
  end
end
