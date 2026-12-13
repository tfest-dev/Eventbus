defmodule EventbusTest do
  use ExUnit.Case, async: false

  setup do
    reset_default_router()
    :ok
  end

  test "topics returns empty list when no events exist" do
    assert Eventbus.topics() == []
  end

  test "subscribers is a read-only list of live processes and their unique patterns" do
    assert Eventbus.subscribers() == []
    for pattern <- ["repo.*", "*", "repo.*"], do: :ok = Eventbus.subscribe(pattern)
    expected = [%{name: nil, pid: self(), alive: true, patterns: ["*", "repo.*"]}]
    assert Eventbus.subscribers() == expected
    assert Eventbus.subscribers() == expected
    assert Eventbus.recent_events() == []
    refute_received {:eventbus_event, _}
  end

  test "import_events imports through public API" do
    assert {:ok, %{imported: 1, failed: 0}} =
             Eventbus.import_events([
               %{
                 "id" => "evt_logged_001",
                 "topic" => "repo.tests.failed",
                 "source" => "file",
                 "ts" => "2026-07-01T09:30:00Z",
                 "payload" => %{}
               }
             ])

    assert [%{id: "evt_logged_001"}] = Eventbus.recent_events()
  end

  defp reset_default_router do
    :ok = Supervisor.terminate_child(Eventbus.Supervisor, Eventbus.Router)

    case Supervisor.restart_child(Eventbus.Supervisor, Eventbus.Router) do
      {:ok, _pid} -> :ok
      {:ok, _pid, _info} -> :ok
    end
  end
end
