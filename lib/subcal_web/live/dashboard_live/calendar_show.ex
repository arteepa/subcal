defmodule SubcalWeb.DashboardLive.CalendarShow do
  @moduledoc """
  Manage one calendar: share links, ICS sources (with live sync status),
  manual events and curation (hide/show).
  """
  use SubcalWeb, :live_view

  alias Subcal.Calendars
  alias Subcal.Calendars.Source
  alias SubcalWeb.SubscribeLinks

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    calendar = Calendars.get_calendar!(socket.assigns.current_scope, id)
    if connected?(socket), do: Calendars.subscribe(calendar)

    {:ok,
     socket
     |> assign(
       calendar: calendar,
       page_title: calendar.name,
       page_url: SubscribeLinks.page_url(calendar),
       feed_url: SubscribeLinks.feed_url(calendar),
       source_form: to_form(Calendars.change_source(%Source{}))
     )
     |> load()}
  end

  @impl true
  def handle_event("validate_source", %{"source" => params}, socket) do
    {:noreply,
     assign(socket,
       source_form: to_form(Calendars.change_source(%Source{}, params), action: :validate)
     )}
  end

  def handle_event("add_source", %{"source" => params}, socket) do
    case Calendars.create_source(socket.assigns.current_scope, socket.assigns.calendar, params) do
      {:ok, _source} ->
        {:noreply,
         socket
         |> put_flash(:info, "Fuente agregada. Sincronizando…")
         |> assign(source_form: to_form(Calendars.change_source(%Source{})))
         |> load()}

      {:error, changeset} ->
        {:noreply, assign(socket, source_form: to_form(changeset, action: :insert))}
    end
  end

  def handle_event("sync_source", %{"id" => id}, socket) do
    source = Calendars.get_source!(socket.assigns.current_scope, socket.assigns.calendar, id)
    Subcal.Sync.sync_source_now(source)

    {:noreply,
     socket |> put_flash(:info, "Sincronizando #{source.name || source.url}…") |> load()}
  end

  def handle_event("toggle_source", %{"id" => id}, socket) do
    source = Calendars.get_source!(socket.assigns.current_scope, socket.assigns.calendar, id)

    {:ok, _} =
      Calendars.update_source(socket.assigns.current_scope, source, %{enabled: !source.enabled})

    {:noreply, load(socket)}
  end

  def handle_event("delete_source", %{"id" => id}, socket) do
    source = Calendars.get_source!(socket.assigns.current_scope, socket.assigns.calendar, id)
    {:ok, _} = Calendars.delete_source(socket.assigns.current_scope, source)
    {:noreply, socket |> put_flash(:info, "Fuente eliminada.") |> load()}
  end

  def handle_event("toggle_hidden", %{"id" => id}, socket) do
    scope = socket.assigns.current_scope
    event = Calendars.get_event!(scope, socket.assigns.calendar, id)
    {:ok, _} = Calendars.set_event_hidden(scope, socket.assigns.calendar, event, !event.hidden)
    {:noreply, load(socket)}
  end

  def handle_event("delete_event", %{"id" => id}, socket) do
    scope = socket.assigns.current_scope
    event = Calendars.get_event!(scope, socket.assigns.calendar, id)
    {:ok, _} = Calendars.delete_event(scope, socket.assigns.calendar, event)
    {:noreply, socket |> put_flash(:info, "Evento eliminado.") |> load()}
  end

  @impl true
  def handle_info({:calendar_changed, _id, _reason}, socket), do: {:noreply, load(socket)}

  defp load(socket) do
    calendar = Calendars.get_calendar!(socket.assigns.current_scope, socket.assigns.calendar.id)

    assign(socket,
      calendar: calendar,
      sources: calendar.sources,
      days: Calendars.upcoming_agenda(calendar, include_hidden: true, limit: 200),
      today: Calendars.Agenda.today(calendar.timezone)
    )
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} wide>
      <.link navigate={~p"/dashboard"} class="text-sm text-muted hover:text-base-content">← Mis calendarios</.link>

      <div class="mt-3 flex flex-wrap items-start justify-between gap-4">
        <div>
          <div class="flex items-center gap-3">
            <span class="size-3 rounded-full" style={"background: #{@calendar.color}"}></span>
            <h1 class="text-3xl font-bold">{@calendar.name}</h1>
          </div>
          <p :if={@calendar.description} class="mt-2 text-muted">{@calendar.description}</p>
        </div>
        <div class="flex gap-2">
          <.link navigate={~p"/#{@calendar.slug}"} class="btn btn-ghost rounded-full" target="_blank">
            <.icon name="hero-arrow-top-right-on-square" class="size-4" /> Ver página
          </.link>
          <.link
            navigate={~p"/dashboard/calendars/#{@calendar}/edit"}
            id="edit-calendar"
            class="btn rounded-full"
          >
            <.icon name="hero-pencil-square" class="size-4" /> Editar
          </.link>
        </div>
      </div>

      <section class="mt-8 grid gap-4 sm:grid-cols-2">
        <div class="rounded-box border border-line bg-base-200 p-5">
          <h2 class="text-sm font-semibold uppercase tracking-wider text-muted">
            Link para compartir
          </h2>
          <div class="mt-3 flex items-center gap-2">
            <input
              type="text"
              readonly
              value={@page_url}
              class="input input-sm flex-1 truncate bg-base-300"
            />
            <button
              id="copy-page"
              type="button"
              phx-hook="CopyToClipboard"
              data-text={@page_url}
              class="btn btn-sm rounded-full"
            >Copiar</button>
          </div>
          <p class="mt-2 text-xs text-muted">
            La gente ve los eventos aquí y puede suscribirse con un toque.
          </p>
        </div>
        <div class="rounded-box border border-line bg-base-200 p-5">
          <h2 class="text-sm font-semibold uppercase tracking-wider text-muted">Feed ICS propio</h2>
          <div class="mt-3 flex items-center gap-2">
            <input
              type="text"
              readonly
              value={@feed_url}
              class="input input-sm flex-1 truncate bg-base-300"
            />
            <button
              id="copy-feed"
              type="button"
              phx-hook="CopyToClipboard"
              data-text={@feed_url}
              class="btn btn-sm rounded-full"
            >Copiar</button>
          </div>
          <p class="mt-2 text-xs text-muted">
            Servido desde nuestra copia: funciona aunque la fuente original falle.
          </p>
        </div>
      </section>

      <section class="mt-10">
        <div class="flex items-end justify-between gap-4">
          <h2 class="text-xl font-bold">Fuentes</h2>
          <p class="text-sm text-muted">Se sincronizan solas cada 30 min.</p>
        </div>

        <ul id="sources" class="mt-4 divide-y divide-line rounded-box border border-line bg-base-200">
          <li :if={@sources == []} class="p-5 text-sm text-muted">
            Aún no hay fuentes. Pega abajo el link ICS de tu calendario.
          </li>
          <li
            :for={source <- @sources}
            id={"source-#{source.id}"}
            class="flex flex-wrap items-center gap-3 p-4"
          >
            <span
              class={["size-2.5 shrink-0 rounded-full", status_dot(Source.status(source))]}
              title={status_label(Source.status(source))}
            ></span>
            <div class="min-w-0 flex-1">
              <p class="truncate font-medium">{source.name || source.url}</p>
              <p class="truncate text-xs text-muted">{source.url}</p>
              <p class="mt-1 text-xs text-muted">
                <%= case Source.status(source) do %>
                  <% :pending -> %>
                    Esperando la primera sincronización…
                  <% :disabled -> %>
                    Pausada
                  <% :error -> %>
                    <span class="text-error">Error: {source.last_error}</span>
                    · último intento {time_ago(source.last_synced_at)}
                  <% :ok -> %>
                    {source.event_count} eventos · actualizada {time_ago(source.last_success_at)}
                <% end %>
              </p>
            </div>
            <div class="flex shrink-0 gap-1">
              <button
                type="button"
                phx-click="sync_source"
                phx-value-id={source.id}
                class="btn btn-ghost btn-sm rounded-full"
                title="Sincronizar ahora"
              >
                <.icon name="hero-arrow-path" class="size-4" />
              </button>
              <button
                type="button"
                phx-click="toggle_source"
                phx-value-id={source.id}
                class="btn btn-ghost btn-sm rounded-full"
                title={if source.enabled, do: "Pausar", else: "Reanudar"}
              >
                <.icon name={if source.enabled, do: "hero-pause", else: "hero-play"} class="size-4" />
              </button>
              <button
                type="button"
                phx-click="delete_source"
                phx-value-id={source.id}
                data-confirm="¿Quitar esta fuente y sus eventos del calendario?"
                class="btn btn-ghost btn-sm rounded-full text-error"
                title="Quitar"
              >
                <.icon name="hero-trash" class="size-4" />
              </button>
            </div>
          </li>
        </ul>

        <.form
          for={@source_form}
          id="source-form"
          phx-change="validate_source"
          phx-submit="add_source"
          class="mt-4 flex flex-col gap-3 sm:flex-row sm:items-start"
        >
          <div class="flex-1">
            <.input
              field={@source_form[:url]}
              type="url"
              placeholder="https://calendar.google.com/calendar/ical/…/public/basic.ics (o webcal://)"
              autocomplete="off"
              spellcheck="false"
              required
            />
          </div>
          <.button class="btn btn-primary rounded-full" phx-disable-with="Agregando…">Agregar fuente</.button>
        </.form>
        <p class="mt-2 text-xs text-muted">
          En Google Calendar: Configuración del calendario → "Dirección pública en formato iCal". El calendario debe ser público.
        </p>
      </section>

      <section class="mt-10">
        <div class="flex items-end justify-between gap-4">
          <h2 class="text-xl font-bold">Eventos próximos</h2>
          <.link
            navigate={~p"/dashboard/calendars/#{@calendar}/events/new"}
            id="new-event"
            class="btn btn-primary btn-sm rounded-full"
          >
            <.icon name="hero-plus" class="size-4" /> Evento manual
          </.link>
        </div>
        <p class="mt-1 text-sm text-muted">
          Oculta lo que no quieras publicar: desaparece de la página y del feed sin borrarse.
        </p>

        <div
          :if={@days == []}
          class="mt-4 rounded-box border border-dashed border-line p-8 text-center text-sm text-muted"
        >
          Sin eventos próximos todavía.
        </div>

        <section :for={day <- @days} id={"day-#{Date.to_iso8601(day.date)}"} class="mt-6">
          <h3 class="text-sm font-bold uppercase tracking-wider text-primary">
            {day_label(day.date)}
            <span
              :if={label = relative_day(day.date, @today)}
              class="ml-2 rounded-full bg-primary/15 px-2 py-0.5 text-xs"
            >{label}</span>
          </h3>
          <ul class="mt-1 divide-y divide-line">
            <li
              :for={event <- day.events}
              id={"event-#{event.id}"}
              class={["flex items-center gap-3 py-3", event.hidden && "opacity-50"]}
            >
              <span class="w-28 shrink-0 text-sm text-muted sm:w-36 sm:whitespace-nowrap">{event_time(
                event,
                @calendar.timezone
              )}</span>
              <div class="min-w-0 flex-1">
                <p class="truncate font-medium">
                  {event.title}
                  <span
                    :if={is_nil(event.source_id)}
                    class="ml-2 rounded-full bg-base-300 px-2 py-0.5 text-xs text-muted"
                  >manual</span>
                  <span
                    :if={event.hidden}
                    class="ml-2 rounded-full bg-base-300 px-2 py-0.5 text-xs text-muted"
                  >oculto</span>
                </p>
                <p :if={event.location} class="truncate text-xs text-muted">{event.location}</p>
              </div>
              <div class="flex shrink-0 gap-1">
                <button
                  type="button"
                  phx-click="toggle_hidden"
                  phx-value-id={event.id}
                  class="btn btn-ghost btn-sm rounded-full"
                  title={if event.hidden, do: "Mostrar", else: "Ocultar"}
                >
                  <.icon
                    name={if event.hidden, do: "hero-eye", else: "hero-eye-slash"}
                    class="size-4"
                  />
                </button>
                <.link
                  :if={is_nil(event.source_id)}
                  navigate={~p"/dashboard/calendars/#{@calendar}/events/#{event}/edit"}
                  class="btn btn-ghost btn-sm rounded-full"
                  title="Editar"
                >
                  <.icon name="hero-pencil" class="size-4" />
                </.link>
                <button
                  :if={is_nil(event.source_id)}
                  type="button"
                  phx-click="delete_event"
                  phx-value-id={event.id}
                  data-confirm="¿Eliminar este evento?"
                  class="btn btn-ghost btn-sm rounded-full text-error"
                  title="Eliminar"
                >
                  <.icon name="hero-trash" class="size-4" />
                </button>
              </div>
            </li>
          </ul>
        </section>
      </section>
    </Layouts.app>
    """
  end

  defp status_dot(:ok), do: "bg-success"
  defp status_dot(:error), do: "bg-error"
  defp status_dot(:pending), do: "bg-warning animate-pulse"
  defp status_dot(:disabled), do: "bg-neutral"

  defp status_label(:ok), do: "Sincronizada"
  defp status_label(:error), do: "Con error"
  defp status_label(:pending), do: "Pendiente"
  defp status_label(:disabled), do: "Pausada"
end
