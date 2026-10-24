defmodule Luminite.AgentRun do
  @moduledoc false

  @type status ::
          :creating
          | :running
          | :waiting_for_background_work
          | :idle
          | :unknown
          | :finished
          | :error
          | :cancelled
          | :expired

  @type t :: %__MODULE__{
          id: String.t(),
          cursor_agent_id: String.t(),
          prompt: String.t(),
          status: status(),
          result_summary: String.t() | nil
        }

  @enforce_keys [:id, :cursor_agent_id, :prompt, :status]
  defstruct id: nil,
            cursor_agent_id: nil,
            prompt: "",
            status: :creating,
            result_summary: nil

  @terminal [:finished, :error, :cancelled, :expired]

  @spec terminal?(status() | t()) :: boolean()
  def terminal?(%__MODULE__{status: status}), do: terminal?(status)
  def terminal?(status) when status in @terminal, do: true
  def terminal?(_), do: false

  @spec reply_text(t()) :: String.t()
  def reply_text(%__MODULE__{result_summary: text}) when is_binary(text) and text != "", do: text
  def reply_text(%__MODULE__{status: status}), do: "agent finished with status #{status}"
end
