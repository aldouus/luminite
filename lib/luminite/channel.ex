defmodule Luminite.Channel do
  @moduledoc """
  Messaging boundary. Production path is iMessage; tests use `Luminite.Channel.Fake`.
  """

  alias Luminite.Message

  @callback send_message(thread_id :: String.t(), text :: String.t()) ::
              {:ok, Message.t()} | {:error, term()}

  @callback parse_inbound(payload :: map()) :: {:ok, Message.t()} | {:error, term()}

  @optional_callbacks parse_inbound: 1

  @spec send_message(String.t(), String.t()) :: {:ok, Message.t()} | {:error, term()}
  def send_message(thread_id, text) do
    impl().send_message(thread_id, text)
  end

  @spec parse_inbound(map()) :: {:ok, Message.t()} | {:error, term()}
  def parse_inbound(payload) do
    impl().parse_inbound(payload)
  end

  defp impl do
    Application.fetch_env!(:luminite, :channel)
  end
end
