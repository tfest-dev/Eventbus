# Eventbus

I built Eventbus to learn a bit of Erlang and Elixir and try the BEAM on
something I'd actually use. If I've left a test run going in another terminal,
I'd quite like to know when it fails.

Eventbus is a small local event bus. My scripts send it events over HTTP and
I can see what's happened in a browser, log selected events to a file or get
a desktop notification.

The BEAM is the virtual machine that runs Erlang and Elixir. It lets lots of
lightweight processes send each other messages. OTP gives me the building
blocks for organising those processes and restarting them when they fail.
Here, a GenServer routes events and each subscriber runs in its own process.

## Getting started

I use [Mise](https://mise.jdx.dev/) with Erlang `27.3.4.16` and Elixir
`1.17.3-otp-27`. With Mise activated in your shell, run these from the project
directory. Mix may prompt you to install Hex and Rebar3 on the first run.

```sh
mise install
mise exec -- mix deps.get
mise exec -- mix run --no-halt
```

Leave that terminal running. Open [the local overview](http://127.0.0.1:4040/)
and click **Refresh** after sending an event. It shows recent payloads, topic
counts and registered subscribers alongside the configured settings.

## Sending and inspecting events

In another terminal in the same directory, build the CLI and try it out.

```sh
mise exec -- mix escript.build --force
./eventbus health
./eventbus emit repo.tests.failed --source repo --json '{"cmd":"mix test","exit_code":1}'
./eventbus recent
./eventbus topics
./eventbus subscribers
```

The CLI connects to the running service. It uses `http://127.0.0.1:4040` by
default. Set `EVENTBUS_URL` if you've changed the local address.

Each event needs a topic and a source. The optional payload is a JSON object.
Eventbus adds a sequential ID and a UTC timestamp. I can also send an event
straight from a script.

```sh
curl -sS http://127.0.0.1:4040/events \
  -H 'content-type: application/json' \
  -d '{"topic":"repo.tests.passed","source":"repo"}'
```

## Logging and notifications

All three subscribers are off by default. To try them, create `config/dev.exs`
with the settings below and restart the service. This file is ignored by Git.

```elixir
import Config

config :eventbus, :console_logger, enabled: true, patterns: ["*"]

config :eventbus, :file_logger,
  enabled: true,
  path: "eventbus_events.jsonl",
  patterns: ["repo.*"]

config :eventbus, :desktop_notify,
  enabled: true,
  command: "notify-send",
  patterns: ["repo.tests.failed"]
```

Here `*` matches everything, `repo.*` matches topics starting with `repo.` and
`repo.tests.failed` matches just that topic. Each subscriber gets one copy even
if several of its patterns match.

The desktop example needs `notify-send` and a running Linux notification
service. Eventbus logs command failures. An enabled notifier doesn't tell
you whether a notification appeared on screen.

## Reading and importing the log

Send the examples again. The file logger appends one JSON object per matching
event. I can read the file directly or import it after restarting Eventbus.

```sh
tail -n 10 eventbus_events.jsonl
./eventbus import eventbus_events.jsonl
./eventbus recent
```

Import keeps the original IDs and timestamps. It fills the recent buffer
without writing to the log or sending notifications. Importing the same file
twice leaves duplicates.

## Tests

```sh
mise exec -- mix test --warnings-as-errors
mise exec -- mix escript.build --force
mise exec -- mix run --no-start test/smoke.exs
```

The smoke test runs the CLI against a temporary loopback listener. It uses
a temporary JSONL file and a small shell script to check notification arguments.
It doesn't need a graphical desktop.

## Limits

- Keep it on the loopback interface. There's no authentication.
- Recent events and topic counts cover the last 100 entries in memory.
  Restarting the router clears the buffer and resets the counter.
- Generated IDs advance past imported sequential IDs in the current session.
  IDs can repeat across sessions.
- The built-in subscribers register again after a router restart. Other
  processes need to resubscribe. Events sent during recovery can be missed.
