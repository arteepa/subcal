defmodule Subcal.ICS.Event do
  @moduledoc """
  A VEVENT as parsed from a feed, before it is stored.

  `dtstart`/`dtend` are either `Date` structs (all-day events) or UTC
  `DateTime` structs. `tzid` keeps the original zone so recurrences can be
  expanded in local time (DST-safe). `dtend` is always present and exclusive,
  following the RFC (an all-day event on the 29th has `dtend` on the 30th).
  """

  @type t :: %__MODULE__{
          uid: String.t(),
          recurrence_id: String.t(),
          summary: String.t(),
          description: String.t() | nil,
          location: String.t() | nil,
          url: String.t() | nil,
          status: String.t() | nil,
          sequence: non_neg_integer,
          all_day: boolean,
          dtstart: Date.t() | DateTime.t(),
          dtend: Date.t() | DateTime.t(),
          tzid: String.t() | nil,
          rrule: map | nil,
          exdates: [Date.t() | DateTime.t()],
          last_modified: DateTime.t() | nil
        }

  defstruct uid: nil,
            recurrence_id: "",
            summary: "",
            description: nil,
            location: nil,
            url: nil,
            status: nil,
            sequence: 0,
            all_day: false,
            dtstart: nil,
            dtend: nil,
            tzid: nil,
            rrule: nil,
            exdates: [],
            last_modified: nil

  @doc "True when the event has a recurrence rule."
  def recurring?(%__MODULE__{rrule: rrule}), do: not is_nil(rrule)

  @doc "True when the event is an override of a recurring instance."
  def override?(%__MODULE__{recurrence_id: rid}), do: rid != ""

  @doc """
  The event's duration as `{:days, n}` for all-day events or `{:seconds, n}`
  for timed events.
  """
  def duration(%__MODULE__{all_day: true, dtstart: %Date{} = s, dtend: %Date{} = e}),
    do: {:days, max(Date.diff(e, s), 1)}

  def duration(%__MODULE__{dtstart: %DateTime{} = s, dtend: %DateTime{} = e}),
    do: {:seconds, max(DateTime.diff(e, s, :second), 0)}

  @doc """
  Start of the event as a UTC `DateTime`. All-day events are anchored at local
  midnight in `tz` (falling back to UTC).
  """
  def starts_at(%__MODULE__{all_day: true, dtstart: %Date{} = d}, tz), do: midnight_utc(d, tz)
  def starts_at(%__MODULE__{dtstart: %DateTime{} = dt}, _tz), do: dt

  def ends_at(%__MODULE__{all_day: true, dtend: %Date{} = d}, tz), do: midnight_utc(d, tz)
  def ends_at(%__MODULE__{dtend: %DateTime{} = dt}, _tz), do: dt

  @doc "Local midnight of `date` in `tz`, expressed in UTC."
  def midnight_utc(%Date{} = date, tz) do
    case DateTime.new(date, ~T[00:00:00], tz || "Etc/UTC") do
      {:ok, dt} -> DateTime.shift_zone!(dt, "Etc/UTC")
      {:gap, _before, after_dt} -> DateTime.shift_zone!(after_dt, "Etc/UTC")
      {:ambiguous, first, _second} -> DateTime.shift_zone!(first, "Etc/UTC")
      {:error, _} -> DateTime.new!(date, ~T[00:00:00], "Etc/UTC")
    end
  end
end
