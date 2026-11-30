defmodule SubcalWeb.CalendarLive.Show do
  @moduledoc """
  Public calendar page: upcoming events grouped by day plus the subscribe flow.
  Reads only from the database and re-renders when a sync finishes.
  """
  use SubcalWeb, :live_view

  alias Subcal.Calendars
  alias Subcal.Calendars.Agenda
  alias SubcalWeb.SubscribeLinks

  @impl true
  def mount(%{"slug" => slug}, _session, socket) do
    case Calendars.get_calendar_by_slug(slug) do
      nil ->
        raise SubcalWeb.NotFoundError, "No encontramos ese calendario"

      calendar ->
        if connected?(socket), do: Calendars.subscribe(calendar)

        {:ok,
         socket
         |> assign(
           calendar: calendar,
           page_title: calendar.name,
           meta_description: calendar.description,
           show_subscribe: false,
           subscribe_panel: nil,
           feed_url: SubscribeLinks.feed_url(calendar),
           webcal_url: SubscribeLinks.webcal_url(calendar),
           google_url: SubscribeLinks.google_url(calendar),
           outlook_url: SubscribeLinks.outlook_url(calendar)
         )
         |> load_agenda()}
    end
  end

  @impl true
  def handle_params(params, _uri, socket) do
    {:noreply, assign(socket, show_subscribe: Map.has_key?(params, "suscribir"))}
  end

  @impl true
  def handle_event("open_subscribe", _params, socket) do
    {:noreply, assign(socket, show_subscribe: true, subscribe_panel: nil)}
  end

  def handle_event("close_subscribe", _params, socket) do
    {:noreply, assign(socket, show_subscribe: false, subscribe_panel: nil)}
  end

  def handle_event("subscribe_panel", %{"panel" => panel}, socket)
      when panel in ~w(apple google outlook other) do
    {:noreply, assign(socket, subscribe_panel: panel)}
  end

  def handle_event("subscribe_panel", _params, socket),
    do: {:noreply, assign(socket, subscribe_panel: nil)}

  @impl true
  def handle_info({:calendar_changed, _id, :calendar}, socket) do
    calendar =
      Calendars.get_calendar_by_slug(socket.assigns.calendar.slug) || socket.assigns.calendar

    {:noreply, socket |> assign(calendar: calendar, page_title: calendar.name) |> load_agenda()}
  end

  def handle_info({:calendar_changed, _id, _reason}, socket), do: {:noreply, load_agenda(socket)}

  defp load_agenda(socket) do
    calendar = socket.assigns.calendar
    days = Calendars.upcoming_agenda(calendar)

    assign(socket,
      days: days,
      today: Agenda.today(calendar.timezone),
      event_count: days |> Enum.map(&length(&1.events)) |> Enum.sum(),
      last_sync:
        calendar.sources
        |> Enum.map(& &1.last_success_at)
        |> Enum.reject(&is_nil/1)
        |> Enum.max(DateTime, fn -> nil end)
    )
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} bare>
      <header class="sticky top-0 z-30 border-b border-line/60 bg-base-100/85 backdrop-blur">
        <div class="mx-auto flex h-16 max-w-3xl items-center justify-between px-5">
          <Layouts.wordmark />
          <button
            id="subscribe-top"
            type="button"
            phx-hook="SmartSubscribe"
            data-webcal={@webcal_url}
            data-google={@google_url}
            class="btn btn-primary btn-sm hidden rounded-full px-5 sm:inline-flex"
          >
            <.icon name="hero-plus" class="size-4" /> Suscribirse
          </button>
        </div>
      </header>

      <div class="mx-auto max-w-3xl px-5 pb-32 pt-10">
        <section class="rise">
          <div class="flex items-center gap-3">
            <span class="size-3 rounded-full" style={"background: #{@calendar.color}"}></span>
            <p class="text-xs font-semibold uppercase tracking-[0.2em] text-muted">Calendario</p>
          </div>
          <h1 id="calendar-name" class="mt-3 text-3xl font-bold sm:text-5xl">{@calendar.name}</h1>
          <p :if={@calendar.description} class="mt-3 max-w-2xl text-lg text-muted">
            {@calendar.description}
          </p>
          <p class="mt-4 text-sm text-muted">
            <span id="event-count">{@event_count}</span>
            {if @event_count == 1, do: "evento próximo", else: "eventos próximos"}
            <span :if={@last_sync}> · actualizado {time_ago(@last_sync)}</span>
          </p>
        </section>

        <section id="agenda" class="mt-10 space-y-10">
          <div
            :if={@days == []}
            class="rounded-box border border-dashed border-line p-10 text-center text-muted"
          >
            <.icon name="hero-calendar" class="mx-auto size-8 opacity-60" />
            <p class="mt-3">Todavía no hay eventos próximos.</p>
            <p class="mt-1 text-sm">Suscríbete y te llegarán cuando se publiquen.</p>
          </div>

          <section :for={day <- @days} id={"day-#{Date.to_iso8601(day.date)}"} class="rise">
            <div class="flex items-baseline gap-3">
              <h2 class="text-xl font-bold uppercase tracking-wider text-primary">
                {day_label(day.date)}
              </h2>
              <span
                :if={label = relative_day(day.date, @today)}
                class="rounded-full bg-primary/15 px-2 py-0.5 text-xs font-semibold text-primary"
              >
                {label}
              </span>
              <span :if={length(day.events) > 1} class="text-xs text-muted">{length(day.events)} eventos</span>
            </div>

            <ul class="mt-2 divide-y divide-line">
              <li :for={event <- day.events} id={"event-#{event.id}"}>
                <.event_row event={event} timezone={@calendar.timezone} />
              </li>
            </ul>
          </section>
        </section>
      </div>

      <div class="fixed inset-x-0 bottom-0 z-30 bg-gradient-to-t from-base-100 via-base-100/95 to-transparent p-4 pt-8 sm:hidden">
        <div class="mx-auto max-w-3xl">
          <button
            id="subscribe-bottom"
            type="button"
            phx-hook="SmartSubscribe"
            data-webcal={@webcal_url}
            data-google={@google_url}
            class="btn btn-primary btn-lg w-full rounded-full shadow-lg"
          >
            Suscribirse al calendario
          </button>
        </div>
      </div>

      <.subscribe_modal
        :if={@show_subscribe}
        panel={@subscribe_panel}
        calendar={@calendar}
        feed_url={@feed_url}
        webcal_url={@webcal_url}
        google_url={@google_url}
        outlook_url={@outlook_url}
      />
    </Layouts.app>
    """
  end

  attr :event, :map, required: true
  attr :timezone, :string, required: true

  defp event_row(assigns) do
    ~H"""
    <article class="group flex gap-4 py-4">
      <div class="w-24 shrink-0 pt-0.5 text-sm text-muted sm:w-36 sm:whitespace-nowrap">
        {event_time(@event, @timezone)}
      </div>
      <div class="min-w-0 flex-1">
        <div class="flex items-start justify-between gap-3">
          <h3 class="text-lg font-semibold leading-snug">
            <%= if @event.url do %>
              <a
                href={@event.url}
                target="_blank"
                rel="noopener noreferrer"
                class="text-base-content transition-colors hover:text-primary"
              >
                {@event.title}
              </a>
            <% else %>
              {@event.title}
            <% end %>
          </h3>
          <a
            :if={@event.url}
            href={@event.url}
            target="_blank"
            rel="noopener noreferrer"
            class="mt-1 shrink-0 text-muted transition-colors group-hover:text-primary"
            aria-label="Abrir link del evento"
          >
            <.icon name="hero-arrow-up-right" class="size-4" />
          </a>
        </div>
        <p :if={@event.description} class="clamp-2 mt-1 whitespace-pre-line text-sm text-muted">
          {@event.description}
        </p>
        <p :if={@event.location} class="mt-2 flex items-center gap-1.5 text-sm text-muted">
          <.icon name="hero-map-pin" class="size-4 opacity-70" />
          <span class="truncate">{@event.location}</span>
        </p>
      </div>
    </article>
    """
  end

  attr :panel, :string, default: nil
  attr :calendar, :map, required: true
  attr :feed_url, :string, required: true
  attr :webcal_url, :string, required: true
  attr :google_url, :string, required: true
  attr :outlook_url, :string, required: true

  defp subscribe_modal(assigns) do
    ~H"""
    <div
      id="subscribe-modal"
      class="fixed inset-0 z-50 flex items-end justify-center sm:items-center"
      role="dialog"
      aria-modal="true"
    >
      <div class="absolute inset-0 bg-black/70" phx-click="close_subscribe"></div>
      <div
        class="relative max-h-[90dvh] w-full max-w-lg overflow-y-auto rounded-t-box border border-line bg-base-200 p-6 shadow-2xl sm:rounded-box"
        phx-window-keydown="close_subscribe"
        phx-key="Escape"
      >
        <div class="flex items-start justify-between gap-4">
          <div>
            <h2 class="text-xl font-bold">Suscribirse</h2>
            <p class="mt-1 text-sm text-muted">
              Las fechas nuevas de <strong class="text-base-content">{@calendar.name}</strong>
              aparecerán solas en tu app de calendario.
            </p>
          </div>
          <button
            type="button"
            phx-click="close_subscribe"
            class="btn btn-ghost btn-sm btn-circle"
            aria-label="Cerrar"
          >
            <.icon name="hero-x-mark" class="size-5" />
          </button>
        </div>

        <%= case @panel do %>
          <% nil -> %>
            <ul class="mt-6 space-y-2">
              <li>
                <button
                  type="button"
                  phx-click="subscribe_panel"
                  phx-value-panel="apple"
                  class="flex w-full items-center gap-4 rounded-box bg-base-300 p-4 text-left transition-colors hover:bg-neutral"
                >
                  <.icon name="hero-device-phone-mobile" class="size-6 text-primary" />
                  <span>
                    <span class="block font-semibold">Apple Calendar</span>
                    <span class="block text-sm text-muted">iPhone, iPad, Mac</span>
                  </span>
                </button>
              </li>
              <li>
                <button
                  type="button"
                  phx-click="subscribe_panel"
                  phx-value-panel="google"
                  class="flex w-full items-center gap-4 rounded-box bg-base-300 p-4 text-left transition-colors hover:bg-neutral"
                >
                  <.icon name="hero-globe-alt" class="size-6 text-primary" />
                  <span>
                    <span class="block font-semibold">Google Calendar</span>
                    <span class="block text-sm text-muted">Android, web, Gmail</span>
                  </span>
                </button>
              </li>
              <li>
                <button
                  type="button"
                  phx-click="subscribe_panel"
                  phx-value-panel="outlook"
                  class="flex w-full items-center gap-4 rounded-box bg-base-300 p-4 text-left transition-colors hover:bg-neutral"
                >
                  <.icon name="hero-envelope" class="size-6 text-primary" />
                  <span>
                    <span class="block font-semibold">Outlook</span>
                    <span class="block text-sm text-muted">Outlook.com, Office 365, Windows</span>
                  </span>
                </button>
              </li>
              <li>
                <button
                  type="button"
                  phx-click="subscribe_panel"
                  phx-value-panel="other"
                  class="flex w-full items-center gap-4 rounded-box bg-base-300 p-4 text-left transition-colors hover:bg-neutral"
                >
                  <.icon name="hero-link" class="size-6 text-primary" />
                  <span>
                    <span class="block font-semibold">Otra app</span>
                    <span class="block text-sm text-muted">Copia el link del feed</span>
                  </span>
                </button>
              </li>
            </ul>
          <% "apple" -> %>
            <.panel_header title="Apple Calendar" />
            <a id="apple-open" href={@webcal_url} class="btn btn-primary mt-4 w-full rounded-full">Abrir en Calendario</a>
            <p class="mt-4 text-sm text-muted">Si no se abre solo:</p>
            <ol class="mt-2 list-decimal space-y-1 pl-5 text-sm text-muted">
              <li>
                En iPhone: Ajustes → Apps → Calendario → Cuentas → Añadir cuenta → Otra → Añadir calendario suscrito.
              </li>
              <li>En Mac: Calendario → Archivo → Nueva suscripción a calendario.</li>
              <li>Pega este link:</li>
            </ol>
            <.copy_row id="copy-webcal" text={@webcal_url} />
          <% "google" -> %>
            <.panel_header title="Google Calendar" />
            <a
              id="google-open"
              href={@google_url}
              target="_blank"
              rel="noopener"
              class="btn btn-primary mt-4 w-full rounded-full"
            >
              Agregar a Google Calendar
            </a>
            <p class="mt-4 text-sm text-muted">
              Manual: en la web de Google Calendar, junto a "Otros calendarios" pulsa + → Desde una URL y pega:
            </p>
            <.copy_row id="copy-google" text={@feed_url} />
            <p class="mt-3 text-xs text-muted">
              Google tarda hasta un día en reflejar cambios; en la app del teléfono aparece después de agregarlo en la web.
            </p>
          <% "outlook" -> %>
            <.panel_header title="Outlook" />
            <a
              id="outlook-open"
              href={@outlook_url}
              target="_blank"
              rel="noopener"
              class="btn btn-primary mt-4 w-full rounded-full"
            >
              Agregar a Outlook.com
            </a>
            <p class="mt-4 text-sm text-muted">
              Manual: Agregar calendario → Suscribirse desde la web y pega:
            </p>
            <.copy_row id="copy-outlook" text={@feed_url} />
          <% "other" -> %>
            <.panel_header title="Link del feed" />
            <p class="mt-4 text-sm text-muted">
              Cualquier app que acepte suscripciones iCalendar (ICS) funciona con este link:
            </p>
            <.copy_row id="copy-feed" text={@feed_url} />
            <p class="mt-3 text-sm text-muted">Versión webcal:</p>
            <.copy_row id="copy-webcal-2" text={@webcal_url} />
        <% end %>
      </div>
    </div>
    """
  end

  attr :title, :string, required: true

  defp panel_header(assigns) do
    ~H"""
    <div class="mt-6 flex items-center gap-3">
      <button type="button" phx-click="subscribe_panel" class="btn btn-ghost btn-sm rounded-full">
        <.icon name="hero-arrow-left" class="size-4" /> Volver
      </button>
      <h3 class="font-semibold">{@title}</h3>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :text, :string, required: true

  defp copy_row(assigns) do
    ~H"""
    <div class="mt-2 flex items-center gap-2">
      <input
        type="text"
        readonly
        value={@text}
        class="input input-sm flex-1 truncate bg-base-300 text-xs"
      />
      <button
        id={@id}
        type="button"
        phx-hook="CopyToClipboard"
        data-text={@text}
        class="btn btn-sm rounded-full"
      >
        Copiar
      </button>
    </div>
    """
  end
end
