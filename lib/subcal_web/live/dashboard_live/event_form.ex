defmodule SubcalWeb.DashboardLive.EventForm do
  @moduledoc "Create or edit a manual event in the calendar's time zone."
  use SubcalWeb, :live_view

  alias Subcal.Calendars
  alias Subcal.Calendars.Event

  @impl true
  def mount(%{"id" => calendar_id} = params, _session, socket) do
    scope = socket.assigns.current_scope
    calendar = Calendars.get_calendar!(scope, calendar_id)

    {event, title} =
      case params do
        %{"event_id" => event_id} ->
          {Calendars.get_event!(scope, calendar, event_id), "Editar evento"}

        _ ->
          {%Event{
             all_day: true,
             start_date: Date.add(Calendars.Agenda.today(calendar.timezone), 1)
           }, "Nuevo evento"}
      end

    if event.source_id,
      do: raise(SubcalWeb.NotFoundError, "Los eventos sincronizados no se editan aquí")

    changeset = Calendars.change_event(calendar, event)

    {:ok,
     assign(socket,
       page_title: title,
       calendar: calendar,
       event: event,
       all_day: Ecto.Changeset.get_field(changeset, :all_day),
       form: to_form(changeset)
     )}
  end

  @impl true
  def handle_event("validate", %{"event" => params}, socket) do
    changeset = Calendars.change_event(socket.assigns.calendar, socket.assigns.event, params)

    {:noreply,
     assign(socket,
       all_day: Ecto.Changeset.get_field(changeset, :all_day),
       form: to_form(changeset, action: :validate)
     )}
  end

  def handle_event("save", %{"event" => params}, socket) do
    %{current_scope: scope, calendar: calendar, event: event} = socket.assigns

    result =
      case event do
        %Event{id: nil} -> Calendars.create_event(scope, calendar, params)
        event -> Calendars.update_event(scope, calendar, event, params)
      end

    case result do
      {:ok, _event} ->
        {:noreply,
         socket
         |> put_flash(:info, "Evento guardado.")
         |> push_navigate(to: ~p"/dashboard/calendars/#{calendar}")}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset, action: :insert))}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <.link
        navigate={~p"/dashboard/calendars/#{@calendar}"}
        class="text-sm text-muted hover:text-base-content"
      >
        ← {@calendar.name}
      </.link>
      <h1 class="mt-3 text-3xl font-bold">{@page_title}</h1>
      <p class="mt-1 text-sm text-muted">Horas en {@calendar.timezone}.</p>

      <.form
        for={@form}
        id="event-form"
        phx-change="validate"
        phx-submit="save"
        class="mt-8 space-y-5"
      >
        <.input field={@form[:title]} label="Título" placeholder="SundaySunday" required />
        <.input field={@form[:all_day]} type="checkbox" label="Todo el día" />

        <div class="grid gap-4 sm:grid-cols-2">
          <.input field={@form[:start_date]} type="date" label="Fecha" required />
          <.input :if={!@all_day} field={@form[:start_time]} type="time" label="Hora de inicio" />
          <.input
            field={@form[:end_date]}
            type="date"
            label={if @all_day, do: "Hasta (opcional)", else: "Fecha de fin (opcional)"}
          />
          <.input :if={!@all_day} field={@form[:end_time]} type="time" label="Hora de fin (opcional)" />
        </div>

        <.input field={@form[:location]} label="Lugar" placeholder="Tabaqueros 16, Centro CDMX" />
        <.input field={@form[:url]} type="url" label="Link" placeholder="https://instagram.com/…" />
        <.input
          field={@form[:description]}
          type="textarea"
          label="Descripción"
          placeholder="Set: 5-7pm. Lineup: …"
        />
        <.input
          field={@form[:hidden]}
          type="checkbox"
          label="Guardar oculto (no se publica todavía)"
        />

        <div class="pt-2">
          <.button class="btn btn-primary rounded-full px-6" phx-disable-with="Guardando…">Guardar</.button>
        </div>
      </.form>
    </Layouts.app>
    """
  end
end
