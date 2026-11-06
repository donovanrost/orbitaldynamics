defmodule OrbitalWorkbenchWeb.CoreComponents do
  @moduledoc "Accessible form primitives styled by the workbench design system."
  use Phoenix.Component

  attr :id, :any, default: nil
  attr :name, :any, default: nil
  attr :label, :string, default: nil
  attr :value, :any, default: nil
  attr :field, Phoenix.HTML.FormField, default: nil
  attr :type, :string, default: "text"
  attr :class, :any, default: "workbench-input"
  attr :errors, :list, default: []
  attr :options, :list, default: []
  attr :prompt, :string, default: nil

  attr :rest, :global,
    include:
      ~w(accept autocomplete disabled max maxlength min minlength multiple pattern placeholder readonly required rows step checked)

  def input(%{field: %Phoenix.HTML.FormField{} = field} = assigns) do
    assigns
    |> assign(field: nil, id: assigns.id || field.id, name: field.name, value: field.value)
    |> input()
  end

  def input(assigns) do
    ~H"""
    <div class="input-component">
      <label :if={@label} for={@id} class="input-label">{@label}</label>
      <%= if @type == "select" do %>
        <select id={@id} name={@name} class={@class} {@rest}>
          <option :if={@prompt} value="">{@prompt}</option>
          {Phoenix.HTML.Form.options_for_select(@options, @value)}
        </select>
      <% else %>
        <input
          id={@id}
          name={@name}
          type={@type}
          value={Phoenix.HTML.Form.normalize_value(@type, @value)}
          class={@class}
          {@rest}
        />
      <% end %>
      <p :for={error <- @errors} class="input-error">{error}</p>
    </div>
    """
  end

  attr :name, :string, required: true
  attr :class, :any, default: nil

  def icon(assigns) do
    ~H"""
    <span class={[@name, @class]} aria-hidden="true"></span>
    """
  end
end
