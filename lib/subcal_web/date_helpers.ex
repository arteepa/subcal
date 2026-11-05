defmodule SubcalWeb.DateHelpers do
  @moduledoc """
  Spanish date/time formatting for templates. Everything here takes the
  calendar's IANA zone explicitly; nothing relies on the server's locale.
  """

  @weekdays ~w(lun mar mié jue vie sáb dom)
  @weekdays_long ~w(lunes martes miércoles jueves viernes sábado domingo)
  @months ~w(ene feb mar abr may jun jul ago sep oct nov dic)
  @months_long ~w(enero febrero marzo abril mayo junio julio agosto septiembre octubre noviembre diciembre)

  @doc ~s(Compact day header: "VIE 29 MAR".)
  def day_label(%Date{} = date) do
    "#{weekday(date)} #{date.day} #{month(date)}" |> String.upcase()
  end

  @doc ~s(Long form: "viernes 29 de marzo de 2026".)
  def long_date(%Date{} = date) do
    "#{Enum.at(@weekdays_long, Date.day_of_week(date) - 1)} #{date.day} de #{Enum.at(@months_long, date.month - 1)} de #{date.year}"
  end

  @doc ~s(Short form without weekday: "29 mar 2026".)
  def short_date(%Date{} = date), do: "#{date.day} #{month(date)} #{date.year}"

  @doc ~s("Hoy", "Mañana" or nil relative to `today`.)
  def relative_day(%Date{} = date, %Date{} = today) do
    case Date.diff(date, today) do
      0 -> "Hoy"
      1 -> "Mañana"
      _ -> nil
    end
  end

  @doc ~s(Local 12-hour time: "9:00 pm".)
  def time_label(%DateTime{} = dt, tz) do
    local = DateTime.shift_zone!(dt, tz)
    {hour, suffix} = twelve_hour(local.hour)
    "#{hour}:#{pad(local.minute)} #{suffix}"
  end

  @doc """
  Time range for an event row: "Todo el día", "9:00 pm" or "9:00 pm – 1:00 am".
  Multi-day all-day events say how many days they span.
  """
  def event_time(%{all_day: true, start_date: %Date{} = s, end_date: %Date{} = e}, _tz) do
    case Date.diff(e, s) do
      n when n <= 1 -> "Todo el día"
      n -> "#{n} días"
    end
  end

  def event_time(%{all_day: true}, _tz), do: "Todo el día"

  def event_time(%{starts_at: %DateTime{} = s, ends_at: %DateTime{} = e}, tz) do
    cond do
      DateTime.compare(s, e) == :eq -> time_label(s, tz)
      true -> "#{time_label(s, tz)} – #{time_label(e, tz)}"
    end
  end

  @doc ~s(Humanised "hace …" for sync timestamps.)
  def time_ago(dt, now \\ DateTime.utc_now())
  def time_ago(nil, _now), do: "nunca"

  def time_ago(%DateTime{} = dt, now) do
    seconds = DateTime.diff(now, dt, :second)

    cond do
      seconds < 60 -> "hace un momento"
      seconds < 3600 -> "hace #{div(seconds, 60)} min"
      seconds < 86_400 -> "hace #{div(seconds, 3600)} h"
      true -> "hace #{div(seconds, 86_400)} d"
    end
  end

  defp weekday(date), do: Enum.at(@weekdays, Date.day_of_week(date) - 1)
  defp month(date), do: Enum.at(@months, date.month - 1)

  defp twelve_hour(0), do: {12, "am"}
  defp twelve_hour(12), do: {12, "pm"}
  defp twelve_hour(h) when h < 12, do: {h, "am"}
  defp twelve_hour(h), do: {h - 12, "pm"}

  defp pad(n) when n < 10, do: "0#{n}"
  defp pad(n), do: Integer.to_string(n)
end
