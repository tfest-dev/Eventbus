defmodule Eventbus.ConsoleLogger do
  @moduledoc """
  Minimal process subscriber that prints matching Eventbus events.
  """

  use GenServer

  require Logger

  def start_link(opts) do
    patterns = Keyword.get(opts, :patterns, [Keyword.get(opts, :pattern, "*")])
    router = Keyword.get(opts, :router, Eventbus.Router)

    GenServer.start_link(__MODULE__, {patterns, router}, opts[:gen_server_opts] || [])
  end

  @impl true
  def init({patterns, router}) do
    Enum.each(patterns, fn pattern ->
      :ok = Eventbus.Router.subscribe(pattern, self(), router)
    end)

    {:ok, %{patterns: patterns}}
  end

  @impl true
  def handle_info({:eventbus_event, event}, state) do
    Logger.info("[eventbus] #{event.ts} #{event.topic} from=#{event.source} id=#{event.id}")
    {:noreply, state}
  end

  def handle_info(_message, state), do: {:noreply, state}
end
