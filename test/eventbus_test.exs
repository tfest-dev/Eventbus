defmodule EventbusTest do
  use ExUnit.Case, async: false

  setup do
    reset_default_router()
    :ok
  end

  test "topics returns empty list when no events exist" do
    assert Eventbus.topics() == []
  end

  defp reset_default_router do
    :ok = Supervisor.terminate_child(Eventbus.Supervisor, Eventbus.Router)

    case Supervisor.restart_child(Eventbus.Supervisor, Eventbus.Router) do
      {:ok, _pid} -> :ok
      {:ok, _pid, _info} -> :ok
    end
  end
end
