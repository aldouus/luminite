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
    session =
      (Map.get(state.sessions, message.thread_id) || Session.new(message.thread_id))
      |> retry_pending_reply(state)

    case dispatch(session, message, state) do
      {:ok, session, :keep_poll} ->
        {:noreply, put_session(state, message.thread_id, session)}

      {:ok, session, %AgentRun{} = run} ->
        state = put_session(state, message.thread_id, session)
        schedule_poll(state, message.thread_id, run.id, run.cursor_agent_id)
        {:noreply, state}

      {:error, reason} ->
        notify_error(state, message.thread_id, "start", reason)
        {:noreply, put_session(state, message.thread_id, session)}
    end
  end

  @impl true
  def handle_call({:get_session, thread_id}, _from, state) do
    {:reply, Map.get(state.sessions, thread_id), state}
  end

  @impl true
  def handle_info({:poll, thread_id, run_id, agent_id}, state) do
    case Map.get(state.sessions, thread_id) do
      %Session{current_run_id: current} when current != run_id ->
        {:noreply, state}

      %Session{} = session ->
        poll_current(session, thread_id, run_id, agent_id, state)

      nil ->
        {:noreply, state}
    end
  end

  defp poll_current(session, thread_id, run_id, agent_id, state) do
    case state.cursor.get_status(agent_id, run_id) do
      {:ok, %AgentRun{} = run} ->
        if AgentRun.terminal?(run) do
          finish_run(session, run, thread_id, agent_id, state)
        else
          schedule_poll(state, thread_id, run_id, agent_id)
          {:noreply, state}
        end

      {:error, reason} ->
        notify_error(state, thread_id, "poll", reason)

        if is_binary(session.pending_prompt) and session.pending_prompt != "" do
          submit_held(%{session | cursor_agent_id: agent_id}, thread_id, agent_id, state)
        else
          {:noreply,
           put_session(state, thread_id, Session.idle(%{session | cursor_agent_id: agent_id}))}
        end
    end
  end

  defp finish_run(session, run, thread_id, agent_id, state) do
    cond do
      is_binary(session.pending_prompt) and session.pending_prompt != "" ->
        submit_held(session, thread_id, agent_id, state)

      true ->
        case newer_run(state, agent_id, run.id) do
          {:ok, newer} ->
            session = Session.attach_run(session, agent_id, newer.id)
            state = put_session(state, thread_id, session)
            schedule_poll(state, thread_id, newer.id, agent_id)
            {:noreply, state}

          :same ->
            deliver(session, run, thread_id, agent_id, state)
        end
    end
  end

  defp submit_held(session, thread_id, agent_id, state) do
    prompt = session.pending_prompt
    session = %{session | pending_prompt: nil}

    case state.cursor.send_followup(agent_id, prompt, []) do
      {:ok, %AgentRun{} = run} ->
        session = Session.attach_run(session, agent_id, run.id)
        state = put_session(state, thread_id, session)
        schedule_poll(state, thread_id, run.id, agent_id)
        {:noreply, state}

      {:ok, {:steered, run_id}} when is_binary(run_id) ->
        session = Session.attach_run(session, agent_id, run_id)
        state = put_session(state, thread_id, session)
        schedule_poll(state, thread_id, run_id, agent_id)
        {:noreply, state}

      {:ok, :queued} ->
        case newer_run(state, agent_id, session.current_run_id) do
          {:ok, newer} ->
            session = Session.attach_run(%{session | queued: true}, agent_id, newer.id)
            state = put_session(state, thread_id, session)
            schedule_poll(state, thread_id, newer.id, agent_id)
            {:noreply, state}

          :same ->
            {:noreply,
             put_session(state, thread_id, Session.idle(%{session | cursor_agent_id: agent_id}))}
        end

      {:error, reason} ->
        notify_error(state, thread_id, "start", reason)

        {:noreply,
         put_session(state, thread_id, Session.idle(%{session | cursor_agent_id: agent_id}))}
    end
  end

  defp deliver(session, run, thread_id, agent_id, state) do
    text = AgentRun.reply_text(run)
    session = retry_pending_reply(%{session | cursor_agent_id: agent_id}, state)

    case send_reply(state, thread_id, text, run.id) do
      :ok ->
        {:noreply, put_session(state, thread_id, Session.awaiting(session))}

      :error ->
        {:noreply, put_session(state, thread_id, Session.hold_reply(session, run.id, text))}
    end
  end

  defp dispatch(%Session{cursor_agent_id: agent_id} = session, message, state)
       when is_binary(agent_id) and agent_id != "" do
    case state.cursor.send_followup(agent_id, message.text, Session.followup_opts(session)) do
      {:ok, %AgentRun{} = run} ->
        {:ok, Session.attach_run(session, agent_id, run.id), run}

      {:ok, {:steered, run_id}} ->
        steered(session, agent_id, run_id, state)

      {:ok, :queued} ->
        poll_or_idle(Session.mark_queued(session), agent_id, state)

      {:error, {:http_error, 409, _body}} ->
        handle_busy(session, message, state)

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
        {:ok, Session.attach_run(session, agent_id, run.id), run}

      {:error, _} = error ->
        error
    end
  end

  defp steered(session, agent_id, run_id, state) do
    previous = session.current_run_id

    if is_binary(run_id) and run_id != "" and run_id != previous do
      session = Session.mark_steered(session, run_id)

      {:ok, Session.attach_run(session, agent_id, run_id),
       %AgentRun{id: run_id, cursor_agent_id: agent_id, prompt: "", status: :running}}
    else
      poll_or_idle(Session.mark_steered(session, run_id), agent_id, state)
    end
  end

  defp poll_or_idle(session, agent_id, state) do
    cond do
      Session.polling?(session) ->
        {:ok, session, :keep_poll}

      true ->
        case state.cursor.latest_run(agent_id) do
          {:ok, %AgentRun{id: id} = run} when is_binary(id) and id != "" ->
            {:ok, Session.attach_run(session, agent_id, id), run}

          other ->
            notify_error(state, session.thread_id, "start", error_reason(other))
            {:ok, Session.idle(%{session | cursor_agent_id: agent_id}), :keep_poll}
        end
    end
  end

  defp handle_busy(session, message, state) do
    if Session.polling?(session) do
      {:ok, Session.hold_prompt(session, message.text), :keep_poll}
    else
      case state.cursor.send_followup(session.cursor_agent_id, message.text, delivery: "steer") do
        {:ok, %AgentRun{} = run} ->
          {:ok, Session.attach_run(session, session.cursor_agent_id, run.id), run}

        {:ok, {:steered, run_id}} ->
          resume_or_idle(session, run_id, state)

        {:ok, :queued} ->
          resume_or_idle(session, session.current_run_id, state)

        _ ->
          {:ok, Session.idle(session), :keep_poll}
      end
    end
  end

  defp resume_or_idle(session, run_id, state) do
    cond do
      is_binary(run_id) and run_id != "" ->
        {:ok, Session.attach_run(session, session.cursor_agent_id, run_id),
         %AgentRun{
           id: run_id,
           cursor_agent_id: session.cursor_agent_id,
           prompt: "",
           status: :running
         }}

      true ->
        case state.cursor.latest_run(session.cursor_agent_id) do
          {:ok, %AgentRun{} = run} ->
            {:ok, Session.attach_run(session, session.cursor_agent_id, run.id), run}

          _ ->
            {:ok, Session.idle(session), :keep_poll}
        end
    end
  end

  defp newer_run(state, agent_id, run_id) do
    case state.cursor.latest_run(agent_id) do
      {:ok, %AgentRun{id: id} = latest} when id != run_id -> {:ok, latest}
      _ -> :same
    end
  end

  defp retry_pending_reply(
         %Session{pending_reply: %{run_id: run_id, text: text}} = session,
         state
       ) do
    case send_reply(state, session.thread_id, text, run_id) do
      :ok -> %{session | pending_reply: nil}
      :error -> session
    end
  end

  defp retry_pending_reply(session, _state), do: session

  defp send_reply(state, thread_id, text, run_id) do
    opts = [run_id: run_id]

    case do_send(state, thread_id, text, opts) do
      :ok ->
        :ok

      {:retry, status} ->
        Logger.warning("luminite send failed thread=#{thread_id} status=#{status}")

        case do_send(state, thread_id, text, opts) do
          :ok ->
            :ok

          {_, status2} ->
            Logger.warning("luminite send failed thread=#{thread_id} status=#{status2}")
            :error
        end

      {:error, status} ->
        Logger.warning("luminite send failed thread=#{thread_id} status=#{status}")
        :error
    end
  end

  defp do_send(state, thread_id, text, opts) do
    case state.channel.send_message(thread_id, text, opts) do
      {:ok, _} -> :ok
      {:error, {:http_error, status, _}} when status in 500..599 -> {:retry, status}
      {:error, {:http_error, status, _}} -> {:error, status}
      {:error, _} -> {:error, 0}
    end
  end

  defp notify_error(state, thread_id, kind, reason) do
    Logger.warning("luminite #{kind} failed thread=#{thread_id} status=#{status_code(reason)}")
    _ = send_reply(state, thread_id, "luminite error: #{kind}_failed", nil)
  end

  defp status_code({:http_error, status, _}), do: status
  defp status_code(_), do: 0

  defp error_reason({:error, reason}), do: reason
  defp error_reason(other), do: other

  defp schedule_poll(state, thread_id, run_id, agent_id) do
    Process.send_after(self(), {:poll, thread_id, run_id, agent_id}, state.poll_interval_ms)
  end

  defp put_session(state, thread_id, session) do
    %{state | sessions: Map.put(state.sessions, thread_id, session)}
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
