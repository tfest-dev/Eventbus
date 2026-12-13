# Build ./eventbus first, then run with mise exec -- mix run --no-start test/smoke.exs
ExUnit.start()

defmodule Eventbus.SmokeTest do
  use ExUnit.Case

  import ExUnit.CaptureLog

  alias Eventbus.ConsoleLogger
  alias Eventbus.Subscribers.{DesktopNotify, FileLogger}

  setup do
    dir = Path.join(System.tmp_dir!(), "eventbus-smoke-#{System.pid()}")
    File.mkdir!(dir)

    on_exit(fn ->
      Application.stop(:eventbus)
      File.rm_rf!(dir)
    end)

    path = Path.join(dir, "events.jsonl")
    command = Path.join(dir, "record-notification")

    File.write!(command, ~S"""
    #!/bin/sh
    printf '%s\n' "$#" "$@" >> "$0.args"
    """)

    File.chmod!(command, 0o700)

    Application.put_all_env(
      eventbus: [
        {Eventbus.HTTP, [enabled: true, ip: {127, 0, 0, 1}, port: 0]},
        console_logger: [enabled: true, patterns: ["*"]],
        file_logger: [enabled: true, path: path, patterns: ["repo.*", "repo.tests.failed"]],
        desktop_notify: [enabled: true, command: command, patterns: ["repo.tests.failed"]]
      ]
    )

    %{path: path, args: command <> ".args"}
  end

  test "live CLI, HTTP, subscribers and a silent import into a fresh service", %{
    path: path,
    args: args
  } do
    url = start_service()
    assert cli(url, ["health"]) =~ "Eventbus is running"
    assert get(url, "/health") == %{"status" => "ok"}
    assert http(url, "/", 200) =~ "No recent events"

    check_subscribers(url)

    {[failed, passed], log} =
      with_log(fn ->
        events = emit_events(url)
        check_overview(url, path)
        check_invalid_requests(url)
        drain_subscribers()
        events
      end)

    assert log =~ "repo.tests.failed from=local repo id=evt_000001"
    assert log =~ "build.finished from=ci id=evt_000003"
    jsonl = File.read!(path)

    assert jsonl |> String.split("\n", trim: true) |> Enum.map(&Jason.decode!/1) == [
             failed,
             passed
           ]

    notification = File.read!(args)
    assert notification == "2\nEventbus: repo.tests.failed\nsource=local repo id=evt_000001\n"

    stop_service(url)
    url = start_service()
    assert get(url, "/events/recent") == %{"events" => []}

    log =
      capture_log(fn ->
        assert cli(url, ["import", path]) =~ "Imported 2 events, failed 0"
        assert get(url, "/events/recent") == %{"events" => [passed, failed]}
        drain_subscribers()
      end)

    refute log =~ "[eventbus]"
    assert File.read!(path) == jsonl
    assert File.read!(args) == notification
    stop_service(url)
  end

  defp check_subscribers(url) do
    registrations = get(url, "/subscribers")

    assert Enum.sort(Enum.map(registrations, & &1["name"])) ==
             ~w(console_logger desktop_notify file_logger)

    subscribers = cli(url, ["subscribers"])

    for row <- registrations do
      assert row["alive"]

      assert subscribers =~
               "#{row["name"]} #{row["pid"]} alive=true patterns=#{Enum.join(row["patterns"], ", ")}"
    end
  end

  defp emit_events(url) do
    assert cli(url, [
             "emit",
             "repo.tests.failed",
             "--source",
             "local repo",
             "--json",
             ~s({"exit_code":1})
           ]) =~
             "Emitted evt_000001 repo.tests.failed"

    passed = post(url, %{topic: "repo.tests.passed", source: "ci"})
    other = post(url, %{topic: "build.finished", source: "ci"})
    assert %{"events" => [^other, ^passed, failed]} = get(url, "/events/recent")
    assert failed["payload"] == %{"exit_code" => 1}
    assert cli(url, ["recent"]) =~ "evt_000002 repo.tests.passed source=ci"

    assert get(url, "/events/topics") ==
             Enum.map([other, passed, failed], fn event ->
               %{"topic" => event["topic"], "count" => 1, "last_seen" => event["ts"]}
             end)

    assert cli(url, ["topics"]) =~ "repo.tests.failed count=1 last_seen=#{failed["ts"]}"

    [failed, passed]
  end

  defp check_overview(url, path) do
    html = http(url, "/", 200)

    for text <- [
          "Running",
          "repo.tests.failed",
          "&quot;exit_code&quot;: 1",
          path,
          "Desktop notifier",
          "Alive"
        ] do
      assert html =~ text
    end
  end

  defp check_invalid_requests(url) do
    assert Jason.decode!(http(url, "/events", 400, "{bad")) == %{"error" => "invalid_json"}

    assert Jason.decode!(http(url, "/events/import", 400, "{}")) == %{
             "error" => "invalid_request_body"
           }

    assert cli(url, ["emit", "", "--source", "test"], 1) =~
             "validation_failed: missing_required_field:topic"
  end

  defp start_service do
    {:ok, _} = Application.ensure_all_started(:eventbus)
    "http://127.0.0.1:#{:ranch.get_port(Eventbus.HTTP.Router.HTTP)}"
  end

  defp stop_service(url) do
    supervisor = Process.whereis(Eventbus.Supervisor)
    :ok = Application.stop(:eventbus)
    refute Process.alive?(supervisor)
    assert cli(url, ["health"], 1) =~ "econnrefused"
  end

  defp drain_subscribers do
    Enum.each([FileLogger, DesktopNotify, ConsoleLogger], &:sys.get_state/1)
  end

  defp cli(url, args, status \\ 0) do
    {output, result} =
      System.cmd(Path.expand("eventbus"), args,
        env: [{"EVENTBUS_URL", url}],
        stderr_to_stdout: true
      )

    assert result == status, "eventbus #{inspect(args)} exited #{result}: #{output}"
    output
  end

  defp get(url, path), do: Jason.decode!(http(url, path, 200))
  defp post(url, event), do: Jason.decode!(http(url, "/events", 201, Jason.encode!(event)))

  defp http(url, path, status, body \\ nil) do
    uri = String.to_charlist(url <> path)

    {method, request} =
      if body, do: {:post, {uri, [], ~c"application/json", body}}, else: {:get, {uri, []}}

    assert {:ok, {{_, ^status, _}, _, response}} =
             :httpc.request(method, request, [timeout: 5_000], body_format: :binary)

    response
  end
end
