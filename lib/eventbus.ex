defmodule Eventbus do
  @moduledoc """
  Public API for the Eventbus event router.
  """

  alias Eventbus.Router

  @doc """
  Emits an event through the default router.
  """
  def emit_event(attrs), do: Router.emit_event(attrs)

  @doc """
  Returns recent events from the default router, newest first.
  """
  def recent_events, do: Router.recent_events()

  @doc """
  Returns topic summaries derived from the default router's recent event
  buffer.
  """
  def topics, do: Router.topics()

  @doc """
  Lists registered PIDs with their patterns, current liveness and built-in
  subscriber name (or `nil` for other processes).
  """
  def subscribers, do: Router.subscribers()

  @doc """
  Imports already-formed events into the default router's recent buffer.
  """
  def import_events(events), do: Router.import_events(events)

  @doc """
  Subscribes `pid` to events whose topic matches `pattern`.

  Patterns are exact topic strings, prefix wildcards ending in `.*` or `*`.
  """
  def subscribe(pattern, pid \\ self()), do: Router.subscribe(pattern, pid)
end
