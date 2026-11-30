defmodule Subcal.Sync.Fetcher do
  @moduledoc """
  HTTP client for ICS sources. Uses conditional requests (`If-None-Match`,
  `If-Modified-Since`) so unchanged feeds cost a 304 instead of a download.

  Returns:

    * `{:ok, %{body: binary, etag: String.t | nil, last_modified: String.t | nil}}`
    * `{:ok, :not_modified}`
    * `{:error, reason}` – reason is a short human readable string.
  """

  alias Subcal.Calendars.Source

  @max_body_bytes 5 * 1024 * 1024
  @user_agent "subcal/1.0 (+https://github.com/arteepa/subcal)"

  @spec fetch(Source.t()) :: {:ok, map} | {:ok, :not_modified} | {:error, String.t()}
  def fetch(%Source{} = source) do
    headers =
      [{"accept", "text/calendar, text/plain;q=0.8, */*;q=0.5"}, {"user-agent", @user_agent}]
      |> maybe_header("if-none-match", source.etag)
      |> maybe_header("if-modified-since", source.last_modified)

    options =
      [
        url: Source.normalize_url(source.url),
        headers: headers,
        receive_timeout: 20_000,
        connect_options: [timeout: 10_000],
        max_redirects: 5,
        retry: false,
        decode_body: false
      ] ++ Keyword.get(Application.get_env(:subcal, __MODULE__, []), :req_options, [])

    case Req.request(options) do
      {:ok, %Req.Response{status: 304}} ->
        {:ok, :not_modified}

      {:ok, %Req.Response{status: 200, body: body} = resp} when is_binary(body) ->
        cond do
          byte_size(body) > @max_body_bytes ->
            {:error, "el archivo supera 5 MB"}

          not String.contains?(body, "BEGIN:VCALENDAR") ->
            {:error, "la respuesta no es un calendario ICS"}

          true ->
            {:ok,
             %{
               body: body,
               etag: header(resp, "etag"),
               last_modified: header(resp, "last-modified")
             }}
        end

      {:ok, %Req.Response{status: status}} ->
        {:error, "la fuente respondió HTTP #{status}"}

      {:error, %{reason: reason}} ->
        {:error, "no se pudo conectar (#{inspect(reason)})"}

      {:error, exception} ->
        {:error, "no se pudo conectar (#{Exception.message(exception)})"}
    end
  end

  defp maybe_header(headers, _name, nil), do: headers
  defp maybe_header(headers, _name, ""), do: headers
  defp maybe_header(headers, name, value), do: headers ++ [{name, value}]

  defp header(resp, name) do
    case Req.Response.get_header(resp, name) do
      [value | _] -> value
      [] -> nil
    end
  end
end
