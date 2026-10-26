defmodule Luminite.Session do
  @moduledoc false

  @type status :: :idle | :running | :awaiting_user

  @type t :: %__MODULE__{
          thread_id: String.t(),
          cursor_agent_id: String.t() | nil,
          status: status(),
          current_run_id: String.t() | nil,
          pending_prompt: String.t() | nil,
          pending_reply: %{run_id: String.t(), text: String.t()} | nil,
          queued: boolean()
        }

  @enforce_keys [:thread_id, :status]
  defstruct thread_id: nil,
            cursor_agent_id: nil,
            status: :idle,
            current_run_id: nil,
            pending_prompt: nil,
            pending_reply: nil,
            queued: false

  @spec new(String.t()) :: t()
  def new(thread_id) when is_binary(thread_id) do
    %__MODULE__{thread_id: thread_id, status: :idle}
  end

  @spec followup_opts(t()) :: keyword()
  def followup_opts(%__MODULE__{status: :running}), do: [delivery: "steer"]
  def followup_opts(%__MODULE__{}), do: []

  @spec polling?(t()) :: boolean()
  def polling?(%__MODULE__{status: :running, current_run_id: id}) when is_binary(id), do: true
  def polling?(%__MODULE__{}), do: false

  @spec attach_run(t(), String.t(), String.t()) :: t()
  def attach_run(%__MODULE__{} = session, agent_id, run_id)
      when is_binary(agent_id) and is_binary(run_id) do
    %{session | status: :running, cursor_agent_id: agent_id, current_run_id: run_id}
  end

  @spec mark_steered(t(), String.t() | nil) :: t()
  def mark_steered(%__MODULE__{} = session, run_id) do
    %{session | status: :running, current_run_id: run_id || session.current_run_id, queued: false}
  end

  @spec mark_queued(t()) :: t()
  def mark_queued(%__MODULE__{} = session) do
    %{session | status: :running, queued: true}
  end

  @spec hold_prompt(t(), String.t()) :: t()
  def hold_prompt(%__MODULE__{} = session, text) when is_binary(text) do
    %{session | pending_prompt: text, status: :running}
  end

  @spec hold_reply(t(), String.t(), String.t()) :: t()
  def hold_reply(%__MODULE__{} = session, run_id, text)
      when is_binary(run_id) and is_binary(text) do
    %{session | pending_reply: %{run_id: run_id, text: text}, status: :idle, current_run_id: nil}
  end

  @spec awaiting(t()) :: t()
  def awaiting(%__MODULE__{} = session) do
    %{
      session
      | status: :awaiting_user,
        current_run_id: nil,
        queued: false,
        pending_prompt: nil,
        pending_reply: nil
    }
  end

  @spec idle(t()) :: t()
  def idle(%__MODULE__{} = session) do
    %{session | status: :idle, current_run_id: nil, queued: false}
  end
end
