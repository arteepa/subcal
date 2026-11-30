defmodule SubcalWeb.DashboardLive.CalendarForm do
  @moduledoc "Create or edit a calendar."
  use SubcalWeb, :live_view

  alias Subcal.Calendars
  alias Subcal.Calendars.Calendar

  @timezones ~w(
    America/Mexico_City America/Hermosillo America/Tijuana America/Monterrey America/Cancun
    America/Chihuahua America/Mazatlan America/Merida America/Bogota America/Lima America/Santiago
    America/Argentina/Buenos_Aires America/Sao_Paulo America/New_York America/Chicago America/Denver
    America/Los_Angeles Europe/Madrid Europe/London Europe/Berlin Etc/UTC
  )

  @impl true
  def mount(params, _session, socket) do
    scope = socket.assigns.current_scope

    {calendar, title} =
      case params do
        %{"id" => id} -> {Calendars.get_calendar!(scope, id), "Editar calendario"}
        _ -> {%Calendar{}, "Nuevo calendario"}
      end

    {:ok,
     assign(socket,
       page_title: title,
       calendar: calendar,
       timezones: timezone_options(calendar.timezone),
       form: to_form(Calendars.change_calendar(calendar))
     )}
  end

  @impl true
  def handle_event("validate", %{"calendar" => params}, socket) do
    changeset = Calendars.change_calendar(socket.assigns.calendar, params)
    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"calendar" => params}, socket) do
    scope = socket.assigns.current_scope

    result =
      case socket.assigns.calendar do
        %Calendar{id: nil} -> Calendars.create_calendar(scope, params)
        calendar -> Calendars.update_calendar(scope, calendar, params)
      end

    case result do
      {:ok, calendar} ->
        {:noreply,
         socket
         |> put_flash(:info, "Calendario guardado.")
         |> push_navigate(to: ~p"/dashboard/calendars/#{calendar}")}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset, action: :insert))}
    end
  end

  def handle_event("delete", _params, socket) do
    {:ok, _} = Calendars.delete_calendar(socket.assigns.current_scope, socket.assigns.calendar)

    {:noreply,
     socket
     |> put_flash(:info, "Calendario eliminado.")
     |> push_navigate(to: ~p"/dashboard")}
  end

  defp timezone_options(current) do
    (@timezones ++ List.wrap(current)) |> Enum.uniq() |> Enum.map(&{&1, &1})
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <.link navigate={back_path(@calendar)} class="text-sm text-muted hover:text-base-content">← Volver</.link>
      <h1 class="mt-3 text-3xl font-bold">{@page_title}</h1>

      <.form
        for={@form}
        id="calendar-form"
        phx-change="validate"
        phx-submit="save"
        class="mt-8 space-y-5"
      >
        <.input field={@form[:name]} label="Nombre" placeholder="Artee (DJ)" required />
        <div>
          <.input
            field={@form[:slug]}
            label="Link público"
            placeholder="artee"
            required
            autocomplete="off"
            spellcheck="false"
          />
          <p class="mt-1 text-xs text-muted">
            Minúsculas, números y guiones. Quedará en {url(~p"/")}<strong>{@form[:slug].value ||
              "tu-link"}</strong>
          </p>
        </div>
        <.input
          field={@form[:description]}
          type="textarea"
          label="Descripción"
          placeholder="Fechas de tocadas y fiestas."
        />
        <.input field={@form[:timezone]} type="select" label="Zona horaria" options={@timezones} />
        <.input field={@form[:color]} type="color" label="Color" />

        <div class="flex items-center justify-between gap-4 pt-2">
          <.button class="btn btn-primary rounded-full px-6" phx-disable-with="Guardando…">Guardar</.button>
          <button
            :if={@calendar.id}
            type="button"
            id="delete-calendar"
            phx-click="delete"
            data-confirm="¿Eliminar este calendario, sus fuentes y eventos? Quien esté suscrito dejará de recibir fechas."
            class="btn btn-ghost rounded-full text-error"
          >
            Eliminar
          </button>
        </div>
      </.form>
    </Layouts.app>
    """
  end

  defp back_path(%Calendar{id: nil}), do: ~p"/dashboard"
  defp back_path(calendar), do: ~p"/dashboard/calendars/#{calendar}"
end
