defmodule SubcalWeb.Layouts do
  @moduledoc """
  Layouts: the root HTML skeleton (`layouts/root.html.heex`) and the `app`
  component that wraps every page with the top bar and flash messages.
  """
  use SubcalWeb, :html

  embed_templates "layouts/*"

  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://phoenix.hexdocs.pm/scopes.html)"

  attr :wide, :boolean, default: false, doc: "use the wider content column"
  attr :bare, :boolean, default: false, doc: "hide the top bar (public pages render their own)"

  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <.topbar :if={!@bare} current_scope={@current_scope} />

    <main class={["px-4 sm:px-6 lg:px-8", if(@bare, do: "", else: "py-10")]}>
      <div class={["mx-auto", if(@wide, do: "max-w-5xl", else: "max-w-2xl")]}>
        {render_slot(@inner_block)}
      </div>
    </main>

    <.flash_group flash={@flash} />
    """
  end

  attr :current_scope, :map, default: nil

  def topbar(assigns) do
    ~H"""
    <header class="sticky top-0 z-30 border-b border-line/60 bg-base-100/85 backdrop-blur">
      <nav class="mx-auto flex h-16 max-w-5xl items-center justify-between px-4 sm:px-6 lg:px-8">
        <.wordmark />
        <ul class="flex items-center gap-1 text-sm">
          <%= if @current_scope do %>
            <li>
              <.link navigate={~p"/dashboard"} class="btn btn-ghost btn-sm rounded-full">Mis calendarios</.link>
            </li>
            <li>
              <.link
                navigate={~p"/users/settings"}
                class="btn btn-ghost btn-sm rounded-full hidden sm:inline-flex"
              >
                Cuenta
              </.link>
            </li>
            <li>
              <.link
                href={~p"/users/log-out"}
                method="delete"
                class="btn btn-ghost btn-sm rounded-full"
              >Salir</.link>
            </li>
          <% else %>
            <li>
              <.link navigate={~p"/users/log-in"} class="btn btn-ghost btn-sm rounded-full">Entrar</.link>
            </li>
            <li>
              <.link navigate={~p"/users/register"} class="btn btn-primary btn-sm rounded-full">Crear cuenta</.link>
            </li>
          <% end %>
        </ul>
      </nav>
    </header>
    """
  end

  attr :class, :string, default: nil

  def wordmark(assigns) do
    ~H"""
    <.link
      navigate={~p"/"}
      class={["text-xl font-bold tracking-tight text-base-content no-underline", @class]}
    >
      sub<span class="text-primary">cal</span>
    </.link>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title="Sin conexión"
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        Intentando reconectar
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title="Algo salió mal"
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        Intentando reconectar
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end
end
