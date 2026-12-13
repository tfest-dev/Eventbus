defmodule Eventbus.ApplicationTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import Eventbus.TestHelpers

  alias Eventbus.{ConsoleLogger, Router, Subscribers}
  alias Eventbus.Subscribers.{DesktopNotify, FileLogger}

  @moduletag capture_log: true

  setup do
    path =
      Path.join(
        System.tmp_dir!(),
        "eventbus_#{System.pid()}_#{System.unique_integer([:positive])}.jsonl"
      )

    parent = self()

    runner = fn command, args, _opts ->
      send(parent, {:notification, command, args})
      {"", 0}
    end

    config = [
      file_logger: [enabled: true, path: path, patterns: ["repo.*", "repo.build"]],
      desktop_notify: [
        enabled: true,
        command: "test-notify",
        patterns: ["repo.build"],
        runner: runner
      ],
      console_logger: [enabled: true, patterns: ["repo.*"]]
    ]

    previous = Keyword.take(Application.get_all_env(:eventbus), Keyword.keys(config))

    on_exit(fn ->
      Application.stop(:eventbus)
      Application.put_all_env(eventbus: previous)
      :ok = Application.start(:eventbus)
      File.rm(path)
    end)

    :ok = Application.stop(:eventbus)
    Application.put_all_env(eventbus: config)
    :ok = Application.start(:eventbus)
    %{path: path}
  end

  test "supervised file logger honours configured patterns and skips imports", %{path: path} do
    {:ok, _} = Eventbus.emit_event(%{topic: "other.topic", source: "test"})
    assert_delivery(path)
  end

  test "a router crash restores every enabled subscriber", %{path: path} do
    old = for module <- [ConsoleLogger, FileLogger, DesktopNotify], do: Process.whereis(module)
    crash_and_wait(Eventbus.Supervisor, Router)
    refute Enum.any?(old, &Process.alive?/1)
    assert_delivery(path)
  end

  test "inspection identifies each active built-in subscriber" do
    registrations = Map.new(Eventbus.subscribers(), &{&1.name, &1})
    assert map_size(registrations) == 3
    assert registrations.console_logger.pid == Process.whereis(ConsoleLogger)
    assert registrations.file_logger.pid == Process.whereis(FileLogger)
    assert registrations.desktop_notify.pid == Process.whereis(DesktopNotify)
    assert registrations.file_logger.patterns == ["repo.*", "repo.build"]
    assert Enum.all?(registrations, fn {_, row} -> row.alive end)
  end

  test "a failed subscriber registers again without restarting its siblings or router", %{
    path: path
  } do
    unaffected = [Router, ConsoleLogger, DesktopNotify]
    before = Enum.map(unaffected, &Process.whereis/1)
    crash_and_wait(Subscribers, FileLogger)
    assert Enum.map(unaffected, &Process.whereis/1) == before
    assert_delivery(path)
  end

  defp crash_and_wait(supervisor, module) do
    old = Process.whereis(module)
    Process.exit(old, :kill)

    assert eventually(fn ->
             case List.keyfind(Supervisor.which_children(supervisor), module, 0) do
               {^module, pid, _, _} when is_pid(pid) -> pid != old
               _ -> false
             end
           end)
  end

  defp assert_delivery(path) do
    {id, log} =
      with_log(fn ->
        {:ok, event} = Eventbus.emit_event(%{topic: "repo.build", source: "test"})
        assert {:ok, %{imported: 1}} = Eventbus.import_events([event])

        # Drain the local subscribers' mailboxes before checking side effects.
        Enum.each([FileLogger, DesktopNotify, ConsoleLogger], &:sys.get_state/1)
        assert [line] = File.read!(path) |> String.split("\n", trim: true)
        assert Jason.decode!(line)["id"] == event.id
        body = "source=test id=#{event.id}"
        assert_received {:notification, "test-notify", ["Eventbus: repo.build", ^body]}
        refute_received {:notification, _, _}
        event.id
      end)

    assert length(Regex.scan(~r/repo\.build from=test id=#{id}/, log)) == 1
  end
end
