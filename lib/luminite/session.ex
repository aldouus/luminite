defmodule Luminite.Session do
  @moduledoc false

  @type status :: :idle | :running | :awaiting_user

  @type t :: %__MODULE__{
          thread_id: String.t(),
          cursor_agent_id: String.t() | nil,
          status: status()
        }

  @enforce_keys [:thread_id, :status]
  defstruct thread_id: nil, cursor_agent_id: nil, status: :idle

  @spec new(String.t()) :: t()
  def new(thread_id) when is_binary(thread_id) do
    %__MODULE__{thread_id: thread_id, status: :idle}
  end

  @spec followup_opts(t()) :: keyword()
  def followup_opts(%__MODULE__{status: :running}), do: [delivery: "steer"]
  def followup_opts(%__MODULE__{}), do: []
end
