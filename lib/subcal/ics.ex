defmodule Subcal.ICS do
  @moduledoc """
  iCalendar (RFC 5545) support: parsing feeds into plain structs, expanding
  recurrences into concrete occurrences and rendering our own feed.

  This module is pure: it never touches the database or the network.
  """

  alias Subcal.ICS.{Event, Parser, Recurrence}

  @type calendar :: %{
          name: String.t() | nil,
          description: String.t() | nil,
          timezone: String.t() | nil,
          events: [Event.t()]
        }

  @doc """
  Parses an ICS document.

  Options:

    * `:default_timezone` – IANA zone used for floating (zone-less) times when
      the feed does not declare `X-WR-TIMEZONE`. Defaults to `"Etc/UTC"`.
  """
  @spec parse(binary, keyword) :: {:ok, calendar} | {:error, term}
  defdelegate parse(binary, opts \\ []), to: Parser

  @doc """
  Expands a list of parsed events into concrete occurrences within the given
  window (`from` inclusive, `until` exclusive, both `DateTime`).

  Recurring masters are expanded with `Subcal.ICS.Recurrence`, overrides
  (`RECURRENCE-ID`) replace their matching occurrence, and `EXDATE`s are removed.
  Non-recurring events are returned as-is when they overlap the window.
  """
  @spec expand([Event.t()], DateTime.t(), DateTime.t()) :: [Event.t()]
  defdelegate expand(events, from, until), to: Recurrence
end
