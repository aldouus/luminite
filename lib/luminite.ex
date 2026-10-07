defmodule Luminite do
  @moduledoc """
  iMessage ↔ Cursor cloud agent bridge.

  Inbound messages enter via `Luminite.Channel.IMessage.Webhook`, the
  `Luminite.Orchestrator` starts or follows a Cursor agent, and replies go out
  through the configured `Luminite.Channel` implementation.
  """
end
