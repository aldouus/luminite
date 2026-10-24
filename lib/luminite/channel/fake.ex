defmodule Luminite.Channel.Fake do
  @moduledoc false

  @behaviour Luminite.Channel

  use Agent

  alias Luminite.Message

  def start_link(_opts \\ []) do
    Agent.start_link(fn -> [] end, name: __MODULE__)
  end

  @impl true
  def send_message(thread_id, text, _opts \\ []) do
    message =
      Message.new(
        id: "out-" <> Integer.to_string(System.unique_integer([:positive])),
        direction: :outbound,
        thread_id: thread_id,
        text: text,
        inserted_at: DateTime.utc_now() |> DateTime.truncate(:second)
      )

    ensure_started()
    Agent.update(__MODULE__, &[message | &1])
    {:ok, message}
  end

  @impl true
  def parse_inbound(payload) when is_map(payload) do
    Luminite.Channel.IMessage.Webhook.normalize(payload)
  end

  @spec outbound() :: [Message.t()]
  def outbound do
    ensure_started()
    Agent.get(__MODULE__, &Enum.reverse/1)
  end

  @spec reset() :: :ok
  def reset do
    ensure_started()
    Agent.update(__MODULE__, fn _ -> [] end)
  end

  defp ensure_started do
    case Process.whereis(__MODULE__) do
      nil ->
        {:ok, _} = start_link([])
        :ok

      _pid ->
        :ok
    end
  end
end
