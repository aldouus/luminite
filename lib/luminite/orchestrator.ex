defmodule Luminite.Orchestrator do
  @moduledoc """
  Maps iMessage threads to Cursor agents: start or follow up, poll to terminal, reply.
  """

  use GenServer

  require Logger

  alias Luminite.AgentRun
  alias Luminite.Channel
  alias Luminite.Cursor.Client
  alias Luminite.Message
  alias Luminite.Session

  def child_spec(opts) do
    name = Keyword.get(opts, :name, __MODULE__)

    %{
      id: name,
      start: {__MODULE__, :start_link, [opts]},
      type: :worker,
      restart: :permanent
    }
  end

  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  @spec handle_inbound(Message.t(), GenServer.server()) :: :ok
  def handle_inbound(%Message{} = message, server \\ __MODULE__) do
    GenServer.cast(server, {:inbound, message})
  end

  @spec get_session(String.t(), GenServer.server()) :: Session.t() | nil
  def get_session(thread_id, server \\ __MODULE__) do
    GenServer.call(server, {:get_session, thread_id})
  end

  @spec await_idle(String.t(), non_neg_integer(), GenServer.server()) ::
          :ok | {:error, :timeout}
  def await_idle(thread_id, timeout_ms \\ 2_000, server \\ __MODULE__) do
    deadline = System.monotonic_time(:millisecond) + timeout_ms
    do_await_idle(thread_id, deadline, server)
  end

  @impl true
  def init(opts) do
    {:ok,
     %{
       sessions: %{},
       channel: Keyword.get(opts, :channel, Channel),
       cursor: Keyword.get(opts, :cursor, Client),
       poll_interval_ms:
         Keyword.get_lazy(opts, :poll_interval_ms, fn ->
           Application.get_env(:luminite, :poll_interval_ms, 500)
         end)
     }}
  end

  @impl true
  def handle_cast({:inbound, %Message{} = message}, state) do
    session = Map.get(state.sessions, message.thread_id) || Session.new(message.thread_id)

    case dispatch(session, message, state) do
      {:ok, session, :steered} ->
        {:noreply, %{state | sessions: Map.put(state.sessions, message.thread_id, session)}}

      {:ok, session, run} ->
        sessions = Map.put(state.sessions, message.thread_id, session)

        Process.send_after(
          self(),
          {:poll, message.thread_id, run.id, run.cursor_agent_id},
          state.poll_interval_ms
        )

        {:noreply, %{state | sessions: sessions}}

      {:error, reason} ->
        _ = notify(state, message.thread_id, "luminite error: #{inspect(reason)}")
        {:noreply, state}
    end
  end

  @impl true
  def handle_call({:get_session, thread_id}, _from, state) do
    {:reply, Map.get(state.sessions, thread_id), state}
  end

  @impl true
  def handle_info({:poll, thread_id, run_id, agent_id}, state) do
    case state.cursor.get_status(agent_id, run_id) do
      {:ok, %AgentRun{} = run} ->
        if AgentRun.terminal?(run) do
          reply = run.result_summary || "agent finished with status #{run.status}"
          status = if notify(state, thread_id, reply) == :ok, do: :awaiting_user, else: :idle

          sessions =
            Map.update!(state.sessions, thread_id, fn session ->
              %{session | status: status, cursor_agent_id: agent_id}
            end)

          {:noreply, %{state | sessions: sessions}}
        else
          Process.send_after(
            self(),
            {:poll, thread_id, run_id, agent_id},
            state.poll_interval_ms
          )

          {:noreply, state}
        end

      {:error, reason} ->
        _ = notify(state, thread_id, "luminite poll error: #{inspect(reason)}")

        sessions =
          Map.update!(state.sessions, thread_id, fn session ->
            %{session | status: :idle, cursor_agent_id: agent_id}
          end)

        {:noreply, %{state | sessions: sessions}}
    end
  end

  defp dispatch(%Session{cursor_agent_id: agent_id} = session, message, state)
       when is_binary(agent_id) and agent_id != "" do
    case state.cursor.send_followup(agent_id, message.text, Session.followup_opts(session)) do
      {:ok, %AgentRun{} = run} ->
        {:ok, %{session | status: :running, cursor_agent_id: agent_id}, run}

      {:ok, :steered} ->
        {:ok, %{session | status: :running, cursor_agent_id: agent_id}, :steered}

      {:error, {:http_error, 409, _body}} ->
        {:ok, %{session | status: :running, cursor_agent_id: agent_id}, :steered}

      {:error, _} = error ->
        error
    end
  end

  defp dispatch(session, message, state) do
    opts = [
      prompt: message.text,
      repo_url: Application.fetch_env!(:luminite, :cursor_repo_url),
      repo_ref: Application.get_env(:luminite, :cursor_repo_ref, "main")
    ]

    case state.cursor.start_agent(opts) do
      {:ok, %{agent_id: agent_id, run: run}} ->
        {:ok, %{session | status: :running, cursor_agent_id: agent_id}, run}

      {:error, _} = error ->
        error
    end
  end

  defp notify(state, thread_id, text) do
    case state.channel.send_message(thread_id, text) do
      {:ok, _} ->
        :ok

      {:error, reason} ->
        Logger.warning("luminite send failed thread=#{thread_id} reason=#{inspect(reason)}")
        :error
    end
  end

  defp do_await_idle(thread_id, deadline, server) do
    case get_session(thread_id, server) do
      %Session{status: status} when status in [:idle, :awaiting_user] ->
        :ok

      _ ->
        if System.monotonic_time(:millisecond) >= deadline do
          {:error, :timeout}
        else
          Process.sleep(10)
          do_await_idle(thread_id, deadline, server)
        end
    end
  end
end
