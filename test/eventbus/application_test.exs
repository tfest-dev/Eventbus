defmodule Eventbus.ApplicationTest do
  use ExUnit.Case, async: false

  alias Eventbus.Subscribers.FileLogger

  setup do
    path = Path.join(System.tmp_dir!(), "eventbus_#{System.unique_integer([:positive])}.jsonl")
    previous = Application.fetch_env!(:eventbus, :file_logger)

    on_exit(fn ->
      Application.stop(:eventbus)
      Application.put_env(:eventbus, :file_logger, previous)
      :ok = Application.start(:eventbus)
      File.rm(path)
    end)

    :ok = Application.stop(:eventbus)
    Application.put_env(:eventbus, :file_logger, enabled: true, path: path, patterns: ["repo.*"])
    :ok = Application.start(:eventbus)
    %{path: path}
  end

  test "supervised file logger honours configured patterns and skips imports", %{path: path} do
    {:ok, _} = Eventbus.emit_event(%{topic: "other.topic", source: "test"})
    {:ok, event} = Eventbus.emit_event(%{topic: "repo.build", source: "test"})
    assert {:ok, %{imported: 1}} = Eventbus.import_events([event])

    {FileLogger, pid, _, _} =
      List.keyfind(Supervisor.which_children(Eventbus.Supervisor), FileLogger, 0)

    :sys.get_state(pid)
    assert [line] = File.read!(path) |> String.split("\n", trim: true)
    assert Jason.decode!(line)["id"] == event.id
  end
end
