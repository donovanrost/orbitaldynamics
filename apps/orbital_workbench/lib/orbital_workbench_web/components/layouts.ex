defmodule OrbitalWorkbenchWeb.Layouts do
  use OrbitalWorkbenchWeb, :html
  embed_templates "layouts/*"

  attr :flash, :map, required: true
  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <div class="workbench-layout">{render_slot(@inner_block)}</div>
    """
  end
end
