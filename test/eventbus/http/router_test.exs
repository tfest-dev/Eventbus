defmodule Eventbus.HTTP.RouterTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  @opts Eventbus.HTTP.Router.init([])

  defp request(method, path, body \\ nil, headers \\ []) do
    method
    |> conn(path, body)
    |> put_req_headers(headers)
    |> Eventbus.HTTP.Router.call(@opts)
  end

  defp put_req_headers(conn, headers) do
    Enum.reduce(headers, conn, fn {key, value}, conn ->
      put_req_header(conn, key, value)
    end)
  end

  defp json_response(conn) do
    Jason.decode!(conn.resp_body)
  end

  setup do
    reset_default_router()
    :ok
  end

  test "GET /health returns 200" do
    conn = request(:get, "/health")

    assert conn.status == 200
    assert json_response(conn) == %{"status" => "ok"}
  end

  test "GET /subscribers serialises a process once with all its patterns" do
    assert json_response(request(:get, "/subscribers")) == []
    :ok = Eventbus.subscribe("repo.*")
    :ok = Eventbus.subscribe("repo.tests.failed")
    conn = request(:get, "/subscribers")

    assert conn.status == 200

    assert json_response(conn) == [
             %{
               "name" => nil,
               "pid" => inspect(self()),
               "alive" => true,
               "patterns" => ["repo.*", "repo.tests.failed"]
             }
           ]
  end

  test "the overview distinguishes empty registrations from configured sinks" do
    conn = request(:get, "/")
    assert conn.status == 200
    assert get_resp_header(conn, "content-type") == ["text/html; charset=utf-8"]

    for text <- [
          "Running",
          ~s(href="/">Refresh),
          "No recent events",
          "No recent topics",
          "No registered subscribers",
          "Console logger",
          "File logger",
          "Desktop notifier",
          "Disabled",
          "eventbus_events.jsonl",
          "notify-send",
          "Notification delivery is unconfirmed"
        ] do
      assert conn.resp_body =~ text
    end
  end

  test "refresh shows event payloads, topic counts and active registrations" do
    refute request(:get, "/").resp_body =~ "build.finished"
    :ok = Eventbus.subscribe("build.*")

    for n <- 1..2 do
      {:ok, _} =
        Eventbus.emit_event(%{topic: "build.finished", source: "local", payload: %{run: n}})
    end

    [summary] = json_response(request(:get, "/events/topics"))
    html = request(:get, "/").resp_body
    assert html =~ "<code>#{summary["topic"]}</code><b>#{summary["count"]}</b>"
    assert html =~ "local · #{summary["last_seen"]}"
    assert html =~ "&quot;run&quot;: 2"
    assert html =~ "evt_000001"
    assert html =~ "Custom subscriber"
    assert html =~ Plug.HTML.html_escape(inspect(self()))
    assert html =~ "build.*"
    assert html =~ "Alive"
  end

  test "the overview escapes imported fields, nested JSON, patterns and configured paths and commands" do
    for {key, field} <- [file_logger: :path, desktop_notify: :command] do
      previous = Application.fetch_env!(:eventbus, key)
      on_exit(fn -> Application.put_env(:eventbus, key, previous) end)

      config =
        Keyword.merge(previous, [
          {field, "<#{field}>"},
          {:patterns, ["<filter>"]},
          {:enabled, true}
        ])

      Application.put_env(:eventbus, key, config)
    end

    :ok = Eventbus.subscribe("<pattern>")

    event = %{
      id: "<id>",
      topic: "<topic>",
      source: "<source>",
      ts: "<ts>",
      payload: %{"<key>" => ["</pre><script>alert(1)</script>", "'&"]}
    }

    assert {:ok, %{imported: 1}} = Eventbus.import_events([event])

    html = request(:get, "/").resp_body

    for field <- ~w(id topic source ts key script pattern path command filter) do
      refute html =~ "<#{field}>"
      assert html =~ "&lt;#{field}&gt;"
    end

    assert html =~ "&#39;&amp;"
    assert html =~ "Enabled"
    refute html =~ "<strong>File logger</strong><small>Alive"
  end

  test "POST /events with valid JSON returns 201 and generated event fields" do
    body = ~s({"topic":"repo.tests.failed","source":"repo","payload":{"cmd":"cargo test"}})

    conn = request(:post, "/events", body, [{"content-type", "application/json"}])

    assert conn.status == 201

    event = json_response(conn)
    assert event["id"] =~ ~r/^evt_\d{6}$/
    assert event["topic"] == "repo.tests.failed"
    assert event["source"] == "repo"
    assert event["payload"] == %{"cmd" => "cargo test"}
    assert {:ok, _datetime, 0} = DateTime.from_iso8601(event["ts"])
  end

  test "POST /events missing topic returns 400" do
    conn =
      request(:post, "/events", ~s({"source":"repo"}), [{"content-type", "application/json"}])

    assert conn.status == 400
    assert json_response(conn)["error"] == "validation_failed"
  end

  test "POST /events missing source returns 400" do
    conn =
      request(:post, "/events", ~s({"topic":"repo.tests.failed"}), [
        {"content-type", "application/json"}
      ])

    assert conn.status == 400
    assert json_response(conn)["error"] == "validation_failed"
  end

  test "POST /events with non-map payload returns 400" do
    conn =
      request(
        :post,
        "/events",
        ~s({"topic":"repo.tests.failed","source":"repo","payload":"bad"}),
        [
          {"content-type", "application/json"}
        ]
      )

    assert conn.status == 400
    assert json_response(conn)["error"] == "validation_failed"
  end

  test "POST /events with invalid JSON returns 400" do
    conn = request(:post, "/events", "{bad", [{"content-type", "application/json"}])

    assert conn.status == 400
    assert json_response(conn) == %{"error" => "invalid_json"}
  end

  test "GET /events/recent returns events newest-first" do
    first =
      request(:post, "/events", ~s({"topic":"http.recent.first","source":"test"}), [
        {"content-type", "application/json"}
      ])
      |> json_response()

    second =
      request(:post, "/events", ~s({"topic":"http.recent.second","source":"test"}), [
        {"content-type", "application/json"}
      ])
      |> json_response()

    conn = request(:get, "/events/recent")

    assert conn.status == 200

    %{"events" => [latest, previous | _]} = json_response(conn)
    assert latest["id"] == second["id"]
    assert previous["id"] == first["id"]
  end

  test "GET /events/topics returns expected summaries" do
    first =
      request(:post, "/events", ~s({"topic":"http.topics.repeated","source":"test"}), [
        {"content-type", "application/json"}
      ])
      |> json_response()

    other =
      request(:post, "/events", ~s({"topic":"http.topics.single","source":"test"}), [
        {"content-type", "application/json"}
      ])
      |> json_response()

    second =
      request(:post, "/events", ~s({"topic":"http.topics.repeated","source":"test"}), [
        {"content-type", "application/json"}
      ])
      |> json_response()

    conn = request(:get, "/events/topics")

    assert conn.status == 200

    assert json_response(conn) == [
             %{
               "topic" => "http.topics.repeated",
               "count" => 2,
               "last_seen" => second["ts"]
             },
             %{
               "topic" => "http.topics.single",
               "count" => 1,
               "last_seen" => other["ts"]
             }
           ]

    assert first["topic"] == second["topic"]
  end

  test "POST /events/import accepts valid array" do
    assert :ok = Eventbus.subscribe("http.*")

    body =
      Jason.encode!([
        %{
          id: "evt_logged_001",
          topic: "http.imported",
          source: "file",
          ts: "2026-07-01T09:30:00Z",
          payload: %{"cmd" => "mix test"}
        }
      ])

    conn = request(:post, "/events/import", body, [{"content-type", "application/json"}])

    assert conn.status == 200
    assert json_response(conn) == %{"imported" => 1, "failed" => 0, "errors" => []}

    recent = request(:get, "/events/recent") |> json_response()
    assert %{"events" => [%{"id" => "evt_logged_001", "topic" => "http.imported"}]} = recent
    refute_received {:eventbus_event, _}
  end

  test "POST /events/import rejects non-array JSON" do
    body =
      Jason.encode!(%{
        id: "evt_logged_001",
        topic: "http.imported",
        source: "file",
        ts: "2026-07-01T09:30:00Z",
        payload: %{}
      })

    conn = request(:post, "/events/import", body, [{"content-type", "application/json"}])

    assert conn.status == 400
    assert json_response(conn) == %{"error" => "invalid_request_body"}
  end

  test "HTTP emission notifies matching subscribers" do
    assert :ok = Eventbus.subscribe("http.subscriber.*")

    conn =
      request(:post, "/events", ~s({"topic":"http.subscriber.matched","source":"test"}), [
        {"content-type", "application/json"}
      ])

    assert conn.status == 201
    assert %{"id" => id} = json_response(conn)
    assert_receive {:eventbus_event, %{id: ^id, topic: "http.subscriber.matched"}}
  end

  defp reset_default_router do
    :ok = Supervisor.terminate_child(Eventbus.Supervisor, Eventbus.Router)

    case Supervisor.restart_child(Eventbus.Supervisor, Eventbus.Router) do
      {:ok, _pid} -> :ok
      {:ok, _pid, _info} -> :ok
    end
  end
end
