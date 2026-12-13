ExUnit.start()

defmodule Eventbus.TestHelpers do
  # Wait for independently delivered process exits with a bounded deadline.
  def eventually(condition, attempts \\ 100) do
    cond do
      condition.() ->
        true

      attempts == 0 ->
        false

      true ->
        Process.sleep(10)
        eventually(condition, attempts - 1)
    end
  end
end
