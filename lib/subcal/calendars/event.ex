defmodule Subcal.Calendars.Event do
  @moduledoc """
  One concrete occurrence shown on a calendar page and emitted in its feed.

  Rows either come from a `source` (synced, identified by `uid` +
  `recurrence_id`) or were created by hand (`source_id` is nil). `starts_at`
  and `ends_at` are always set in UTC so listing and ordering never need to
  know about all-day vs timed events; `start_date`/`end_date` carry the local
  dates for all-day events (end exclusive, like RFC 5545).
  """
  use Ecto.Schema
  import Ecto.Changeset

  schema "events" do
    field :uid, :string
    field :recurrence_id, :string, default: ""
    field :title, :string
    field :description, :string
    field :location, :string
    field :url, :string
    field :status, :string

    field :all_day, :boolean, default: false
    field :starts_at, :utc_datetime
    field :ends_at, :utc_datetime
    field :start_date, :date
    field :end_date, :date

    field :sequence, :integer, default: 0
    field :hidden, :boolean, default: false
    field :source_last_modified, :utc_datetime

    # Form-only fields for manual events (interpreted in the calendar's zone).
    field :start_time, :time, virtual: true
    field :end_time, :time, virtual: true

    belongs_to :calendar, Subcal.Calendars.Calendar
    belongs_to :source, Subcal.Calendars.Source

    timestamps(type: :utc_datetime)
  end

  @doc """
  Changeset for events created or edited by hand in the dashboard.

  Takes the calendar's `timezone` to turn the local date/time fields into UTC
  instants. All-day events ignore the time fields; timed events default to a
  one-hour duration when no end time is given.
  """
  def manual_changeset(event, attrs, timezone) do
    event
    |> cast(attrs, [
      :title,
      :description,
      :location,
      :url,
      :all_day,
      :start_date,
      :end_date,
      :start_time,
      :end_time,
      :hidden
    ])
    |> update_change(:title, &String.trim/1)
    |> validate_required([:title, :start_date])
    |> validate_length(:title, min: 1, max: 200)
    |> validate_length(:location, max: 200)
    |> validate_length(:description, max: 5000)
    |> validate_url(:url)
    |> put_manual_instants(timezone)
    |> put_uid()
  end

  @doc "Populates the virtual time fields from stored instants so forms can edit them."
  def load_form_fields(%__MODULE__{all_day: true} = event, _timezone), do: event

  def load_form_fields(
        %__MODULE__{starts_at: %DateTime{} = s, ends_at: %DateTime{} = e} = event,
        timezone
      ) do
    local_start = DateTime.shift_zone!(s, timezone)
    local_end = DateTime.shift_zone!(e, timezone)

    %__MODULE__{
      event
      | start_date: DateTime.to_date(local_start),
        start_time: local_start |> DateTime.to_time() |> Time.truncate(:second),
        end_date: DateTime.to_date(local_end),
        end_time: local_end |> DateTime.to_time() |> Time.truncate(:second)
    }
  end

  def load_form_fields(event, _timezone), do: event

  defp put_manual_instants(changeset, timezone) do
    if changeset.valid? do
      all_day = get_field(changeset, :all_day) || false
      start_date = get_field(changeset, :start_date)
      end_date = get_field(changeset, :end_date) || start_date

      if all_day do
        end_date =
          if Date.compare(end_date, start_date) == :gt,
            do: end_date,
            else: Date.add(start_date, 1)

        changeset
        |> put_change(:starts_at, Subcal.ICS.Event.midnight_utc(start_date, timezone))
        |> put_change(:ends_at, Subcal.ICS.Event.midnight_utc(end_date, timezone))
        |> put_change(:start_date, start_date)
        |> put_change(:end_date, end_date)
      else
        start_time = get_field(changeset, :start_time)

        if is_nil(start_time) do
          add_error(
            changeset,
            :start_time,
            "indica la hora o marca el evento como de día completo"
          )
        else
          starts_at = local_to_utc(start_date, start_time, timezone)

          ends_at =
            case get_field(changeset, :end_time) do
              nil ->
                DateTime.add(starts_at, 3600, :second)

              end_time ->
                # "9pm to 1am" on the same date means it ends the next morning.
                end_date =
                  if Date.compare(end_date, start_date) == :eq and
                       Time.compare(end_time, start_time) == :lt,
                     do: Date.add(end_date, 1),
                     else: end_date

                local_to_utc(end_date, end_time, timezone)
            end

          ends_at =
            if DateTime.compare(ends_at, starts_at) == :lt,
              do: DateTime.add(starts_at, 3600, :second),
              else: ends_at

          changeset
          |> put_change(:starts_at, starts_at)
          |> put_change(:ends_at, ends_at)
          |> put_change(:end_date, end_date)
        end
      end
    else
      changeset
    end
  end

  defp put_uid(changeset) do
    case get_field(changeset, :uid) do
      nil -> put_change(changeset, :uid, Ecto.UUID.generate())
      _ -> changeset
    end
  end

  defp local_to_utc(date, time, timezone) do
    case DateTime.new(date, time, timezone) do
      {:ok, dt} -> DateTime.shift_zone!(dt, "Etc/UTC")
      {:gap, _before, after_dt} -> DateTime.shift_zone!(after_dt, "Etc/UTC")
      {:ambiguous, first, _} -> DateTime.shift_zone!(first, "Etc/UTC")
      {:error, _} -> DateTime.new!(date, time, "Etc/UTC")
    end
  end

  defp validate_url(changeset, field) do
    validate_change(changeset, field, fn ^field, url ->
      case URI.new(url) do
        {:ok, %URI{scheme: scheme, host: host}}
        when scheme in ["http", "https"] and is_binary(host) ->
          []

        _ ->
          [{field, "debe ser un link http(s)://"}]
      end
    end)
  end
end
