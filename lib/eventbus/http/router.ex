defmodule Eventbus.HTTP.Router do
  @moduledoc """
  Local HTTP interface for emitting and reading Eventbus events.
  """

  use Plug.Router

  plug(:match)
  plug(:dispatch)

  get "/" do
    conn
    |> put_resp_content_type("text/html")
    |> put_resp_header("cache-control", "no-store")
    |> send_resp(200, Eventbus.HTTP.Overview.render())
  end

  get "/health" do
    send_json(conn, 200, %{status: "ok"})
  end

  get "/subscribers" do
    subscribers = Enum.map(Eventbus.subscribers(), fn row -> %{row | pid: inspect(row.pid)} end)
    send_json(conn, 200, subscribers)
  end

  post "/events" do
    with :ok <- require_json_content_type(conn),
         {:ok, attrs} <- read_json_map(conn),
         {:ok, event} <- Eventbus.emit_event(attrs) do
      send_json(conn, 201, event_to_map(event))
    else
      {:error, :unsupported_content_type} ->
        send_json(conn, 415, %{error: "unsupported_content_type"})

      {:error, :invalid_json} ->
        send_json(conn, 400, %{error: "invalid_json"})

      {:error, :invalid_request_body} ->
        send_json(conn, 400, %{error: "invalid_request_body"})

      {:error, reason} ->
        send_json(conn, 400, %{error: "validation_failed", reason: format_reason(reason)})
    end
  end

  post "/events/import" do
    with :ok <- require_json_content_type(conn),
         {:ok, events} <- read_json_array(conn),
         {:ok, summary} <- Eventbus.import_events(events) do
      send_json(conn, 200, summary)
    else
      {:error, :unsupported_content_type} ->
        send_json(conn, 415, %{error: "unsupported_content_type"})

      {:error, :invalid_json} ->
        send_json(conn, 400, %{error: "invalid_json"})

      {:error, :invalid_request_body} ->
        send_json(conn, 400, %{error: "invalid_request_body"})

      {:error, reason} ->
        send_json(conn, 400, %{error: "import_failed", reason: format_reason(reason)})
    end
  end

  get "/events/recent" do
    events = Eventbus.recent_events() |> Enum.map(&event_to_map/1)

    send_json(conn, 200, %{events: events})
  end

  get "/events/topics" do
    send_json(conn, 200, Eventbus.topics())
  end

  match _ do
    send_json(conn, 404, %{error: "not_found"})
  end

  defp require_json_content_type(conn) do
    case Plug.Conn.get_req_header(conn, "content-type") do
      [content_type | _] ->
        if String.starts_with?(String.downcase(content_type), "application/json") do
          :ok
        else
          {:error, :unsupported_content_type}
        end

      [] ->
        {:error, :unsupported_content_type}
    end
  end

  defp read_json_map(conn) do
    read_json(conn, fn
      decoded when is_map(decoded) -> {:ok, decoded}
      _decoded -> {:error, :invalid_request_body}
    end)
  end

  defp read_json_array(conn) do
    read_json(conn, fn
      decoded when is_list(decoded) -> {:ok, decoded}
      _decoded -> {:error, :invalid_request_body}
    end)
  end

  defp read_json(conn, validate) do
    case Plug.Conn.read_body(conn) do
      {:ok, body, _conn} ->
        decode_json(body, validate)

      {:more, _partial, _conn} ->
        {:error, :invalid_request_body}

      {:error, _reason} ->
        {:error, :invalid_request_body}
    end
  end

  defp decode_json(body, validate) do
    case Jason.decode(body) do
      {:ok, decoded} -> validate.(decoded)
      {:error, _reason} -> {:error, :invalid_json}
    end
  end

  defp send_json(conn, status, body) do
    conn
    |> Plug.Conn.put_resp_content_type("application/json")
    |> Plug.Conn.send_resp(status, Jason.encode!(body))
  end

  defp event_to_map(event) do
    %{
      id: event.id,
      topic: event.topic,
      source: event.source,
      ts: event.ts,
      payload: event.payload
    }
  end

  defp format_reason({:missing_required_field, field}), do: "missing_required_field:#{field}"
  defp format_reason(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp format_reason(reason), do: inspect(reason)
end
