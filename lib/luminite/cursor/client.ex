defmodule Luminite.Cursor.Client do
  @moduledoc """
  Cursor Cloud Agents API boundary.
  """

  alias Luminite.AgentRun

  @type start_opts :: [
          prompt: String.t(),
          repo_url: String.t(),
          repo_ref: String.t()
        ]

  @callback start_agent(start_opts()) ::
              {:ok, %{agent_id: String.t(), run: AgentRun.t()}} | {:error, term()}

  @callback get_status(agent_id :: String.t(), run_id :: String.t()) ::
              {:ok, AgentRun.t()} | {:error, term()}

  @callback send_followup(agent_id :: String.t(), prompt :: String.t(), opts :: keyword()) ::
              {:ok, AgentRun.t()}
              | {:ok, :queued}
              | {:ok, {:steered, String.t() | nil}}
              | {:error, term()}

  @callback latest_run(agent_id :: String.t()) :: {:ok, AgentRun.t()} | {:error, term()}

  @spec start_agent(start_opts()) ::
          {:ok, %{agent_id: String.t(), run: AgentRun.t()}} | {:error, term()}
  def start_agent(opts), do: impl().start_agent(opts)

  @spec get_status(String.t(), String.t()) :: {:ok, AgentRun.t()} | {:error, term()}
  def get_status(agent_id, run_id), do: impl().get_status(agent_id, run_id)

  @spec send_followup(String.t(), String.t(), keyword()) ::
          {:ok, AgentRun.t()}
          | {:ok, :queued}
          | {:ok, {:steered, String.t() | nil}}
          | {:error, term()}
  def send_followup(agent_id, prompt, opts \\ []),
    do: impl().send_followup(agent_id, prompt, opts)

  @spec latest_run(String.t()) :: {:ok, AgentRun.t()} | {:error, term()}
  def latest_run(agent_id), do: impl().latest_run(agent_id)

  defp impl do
    Application.fetch_env!(:luminite, :cursor_client)
  end
end
