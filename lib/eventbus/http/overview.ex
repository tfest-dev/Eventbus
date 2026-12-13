defmodule Eventbus.HTTP.Overview do
  @moduledoc false

  alias Eventbus.{Router, Subscribers}

  def render do
    events = Eventbus.recent_events()
    topics = Router.summarise_topics(events)
    subscribers = Eventbus.subscribers()

    """
    <!doctype html>
    <html lang="en-GB">
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>Eventbus · Local overview</title>
      <style>
        * { box-sizing: border-box }
        body { margin: 0 auto; max-width: 1160px; padding: 0 4% 3rem; background: #f4f6fa;
               color: #17293d; font: 15px/1.55 system-ui, sans-serif; overflow-wrap: anywhere }
        header, .row { display: flex; align-items: baseline; justify-content: space-between; gap: 1rem }
        header { align-items: center; padding: 2rem 0 }
        h1 { font-size: 1.6rem; letter-spacing: -.04em; margin: 0 }
        header span { margin-right: auto; font-weight: 600; color: #087357 }
        header span::before { content: "● "; color: #09976d }
        a { padding: .5rem 1rem; background: #224bb5; color: white; text-decoration: none; border-radius: .45rem }
        a:hover, a:focus-visible { background: #163688 }
        main { display: grid; grid-template-columns: 1.7fr 1fr; gap: 1.25rem; align-items: start }
        section { background: white; border: 1px solid #dce2ed; border-radius: .8rem; overflow: hidden }
        aside { display: grid; gap: 1.25rem; min-width: 0 }
        h2, article, .empty { padding: 1rem 1.25rem; margin: 0 }
        h2 { font-size: 1rem }
        article, .empty, footer { border-top: 1px solid #e7ebf1 }
        b { color: #224bb5; font-variant-numeric: tabular-nums }
        code, pre { font: .875rem/1.5 ui-monospace, monospace }
        pre { white-space: pre-wrap; margin: .75rem 0 0; padding: .75rem; border-radius: .4rem; background: #f4f6fa }
        p, footer, small { color: #536379; font-size: .85rem; margin: .25rem 0 0 }
        footer { padding: .8rem 1.25rem }
        @media (max-width: 760px) { main { display: block } aside { margin-top: 1.25rem } header { gap: .5rem } }
      </style>
    </head>
    <body>
      <header><h1>Eventbus</h1><span>Running</span><a href="/">Refresh</a></header>
      <main>
        <section>
          <h2 class="row">Recent events <b>#{length(events)}</b></h2>
          #{rows(events, "No recent events", &event/1)}
        </section>
        <aside>
          <section>
            <h2>Recent topics</h2>
            #{rows(topics, "No recent topics", &topic/1)}
          </section>
          <section>
            <h2>Registered subscribers</h2>
            #{rows(subscribers, "No registered subscribers", &subscriber/1)}
          </section>
          <section>
            <h2>Configuration</h2>
            #{Enum.map_join(Subscribers.configuration(), &configuration/1)}
            <footer>Notification delivery is unconfirmed, even when enabled.</footer>
          </section>
        </aside>
      </main>
    </body>
    </html>
    """
  end

  defp rows([], message, _render), do: ~s(<p class="empty">#{message}</p>)
  defp rows(items, _message, render), do: Enum.map_join(items, render)

  defp event(event) do
    """
    <article>
      <div class="row"><strong>#{escape(event.topic)}</strong><small>#{escape(event.id)}</small></div>
      <p>#{escape(event.source)} · #{escape(event.ts)}</p>
      <pre>#{escape(Jason.encode!(event.payload, pretty: true))}</pre>
    </article>
    """
  end

  defp topic(summary) do
    """
    <article class="row"><code>#{escape(summary.topic)}</code><b>#{summary.count}</b></article>
    """
  end

  defp subscriber(row) do
    """
    <article>
      <div class="row"><strong>#{label(row.name)}</strong><small>#{if row.alive, do: "Alive", else: "Stopped"}</small></div>
      <p>#{escape(inspect(row.pid))}</p>
      <code>#{patterns(row.patterns)}</code>
    </article>
    """
  end

  defp configuration({key, config}) do
    detail =
      case key do
        :file_logger -> "<p>JSONL file · #{escape(config[:path])}</p>"
        :desktop_notify -> "<p>Command · #{escape(config[:command])}</p>"
        :console_logger -> ""
      end

    """
    <article>
      <div class="row"><strong>#{label(key)}</strong><small>#{if config[:enabled], do: "Enabled", else: "Disabled"}</small></div>
      <code>#{patterns(config[:patterns] || [])}</code>
      #{detail}
    </article>
    """
  end

  defp label(:console_logger), do: "Console logger"
  defp label(:file_logger), do: "File logger"
  defp label(:desktop_notify), do: "Desktop notifier"
  defp label(nil), do: "Custom subscriber"

  defp patterns(patterns), do: Enum.map_join(patterns, ", ", &escape/1)
  defp escape(value), do: value |> to_string() |> Plug.HTML.html_escape()
end
