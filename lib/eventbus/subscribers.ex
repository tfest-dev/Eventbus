defmodule Eventbus.Subscribers do
  @moduledoc """
  Supervises each configured subscriber independently of its siblings.
  """

  use Supervisor

  alias Eventbus.Subscribers.{DesktopNotify, FileLogger}

  @subscribers [
    console_logger: Eventbus.ConsoleLogger,
    file_logger: FileLogger,
    desktop_notify: DesktopNotify
  ]

  def start_link(_opts), do: Supervisor.start_link(__MODULE__, [], name: __MODULE__)

  def name_for(pid) do
    Enum.find_value(@subscribers, fn {key, module} ->
      if Process.whereis(module) == pid, do: key
    end)
  end

  def configuration do
    for {key, _module} <- @subscribers, do: {key, Application.get_env(:eventbus, key, [])}
  end

  @impl true
  def init([]) do
    children =
      for {key, config} <- configuration(), config[:enabled] do
        module = Keyword.fetch!(@subscribers, key)
        {module, Keyword.put(config, :gen_server_opts, name: module)}
      end

    Supervisor.init(children, strategy: :one_for_one)
  end
end
