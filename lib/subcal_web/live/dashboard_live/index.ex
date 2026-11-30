defmodule SubcalWeb.DashboardLive.Index do
  @moduledoc "The user's calendars."
  use SubcalWeb, :live_view

  alias Subcal.Calendars
  alias Subcal.Calendars.Source

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       page_title: "Mis calendarios",
       calendars: Calendars.list_calendars(socket.assigns.current_scope)
     )}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} wide>
      <div class="flex flex-wrap items-end justify-between gap-4">
        <div>
          <p class="text-xs font-semibold uppercase tracking-[0.2em] text-muted">Panel</p>
          <h1 class="mt-2 text-3xl font-bold">Mis calendarios</h1>
        </div>
        <.link
          navigate={~p"/dashboard/calendars/new"}
          id="new-calendar"
          class="btn btn-primary rounded-full"
        >
          <.icon name="hero-plus" class="size-4" /> Nuevo calendario
        </.link>
      </div>

      <div
        :if={@calendars == []}
        class="mt-10 rounded-box border border-dashed border-line p-10 text-center"
      >
        <.icon name="hero-calendar-days" class="mx-auto size-8 text-primary" />
        <h2 class="mt-4 text-lg font-semibold">Crea tu primer calendario</h2>
        <p class="mx-auto mt-2 max-w-md text-sm text-muted">
          Un calendario tiene un link público (por ejemplo <code class="rounded bg-base-300 px-1">/artee</code>),
          una o más fuentes ICS y los eventos que agregues a mano.
        </p>
        <.link navigate={~p"/dashboard/calendars/new"} class="btn btn-primary mt-6 rounded-full">Empezar</.link>
      </div>

      <ul id="calendars" class="mt-8 grid gap-4 sm:grid-cols-2">
        <li :for={calendar <- @calendars} id={"calendar-#{calendar.id}"}>
          <.link
            navigate={~p"/dashboard/calendars/#{calendar}"}
            class="block rounded-box border border-line bg-base-200 p-5 transition-colors hover:border-primary/60"
          >
            <div class="flex items-center gap-3">
              <span class="size-3 rounded-full" style={"background: #{calendar.color}"}></span>
              <h2 class="text-lg font-semibold text-base-content">{calendar.name}</h2>
            </div>
            <p class="mt-1 text-sm text-muted">/{calendar.slug}</p>
            <p class="mt-4 flex flex-wrap gap-2 text-xs text-muted">
              <span class="rounded-full bg-base-300 px-2 py-0.5">
                {length(calendar.sources)} {if length(calendar.sources) == 1,
                  do: "fuente",
                  else: "fuentes"}
              </span>
              <span
                :for={source <- calendar.sources}
                class={["rounded-full px-2 py-0.5", status_class(Source.status(source))]}
              >
                {status_label(Source.status(source))}
              </span>
            </p>
          </.link>
        </li>
      </ul>
    </Layouts.app>
    """
  end

  defp status_class(:ok), do: "bg-success/15 text-success"
  defp status_class(:error), do: "bg-error/15 text-error"
  defp status_class(:pending), do: "bg-warning/15 text-warning"
  defp status_class(:disabled), do: "bg-base-300 text-muted"

  defp status_label(:ok), do: "sincronizada"
  defp status_label(:error), do: "con error"
  defp status_label(:pending), do: "pendiente"
  defp status_label(:disabled), do: "pausada"
end
