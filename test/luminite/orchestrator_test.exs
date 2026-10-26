defmodule Luminite.OrchestratorTest do
  use ExUnit.Case, async: false

  alias Luminite.AgentRun
  alias Luminite.Channel.Fake, as: FakeChannel
  alias Luminite.Cursor.Fake, as: FakeCursor
  alias Luminite.Message
  alias Luminite.Orchestrator

  defmodule StaleBusyCursor do
    def start_agent(opts) do
      {:ok,
       %{
         agent_id: "bc-1",
         run: %AgentRun{
           id: "run-1",
           cursor_agent_id: "bc-1",
           prompt: opts[:prompt],
           status: :running
         }
       }}
    end

    def get_status(_agent, "run-stale") do
      {:ok,
       %AgentRun{
         id: "run-stale",
         cursor_agent_id: "bc-1",
         prompt: "",
         status: :finished,
         result_summary: "stale result"
       }}
    end

    def get_status(_agent, "run-1") do
      {:ok, %AgentRun{id: "run-1", cursor_agent_id: "bc-1", prompt: "", status: :running}}
    end

    def send_followup(_agent, _prompt, _opts) do
      {:error, {:http_error, 409, %{"code" => "agent_busy"}}}
    end

    def latest_run(_), do: {:error, :not_found}
  end

  defmodule IdleBusyCursor do
    def start_agent(opts) do
      {:ok,
       %{
         agent_id: "bc-2",
         run: %AgentRun{
           id: "run-done",
           cursor_agent_id: "bc-2",
           prompt: opts[:prompt],
           status: :finished,
           result_summary: "done"
         }
       }}
    end

    def get_status(_agent, "run-done") do
      {:ok,
       %AgentRun{
         id: "run-done",
         cursor_agent_id: "bc-2",
         prompt: "",
         status: :finished,
         result_summary: "done"
       }}
    end

    def send_followup(_agent, _prompt, _opts) do
      {:error, {:http_error, 409, %{"code" => "agent_busy"}}}
    end

    def latest_run(_), do: {:error, :not_found}
  end

  defmodule QueuedAfterIdleCursor do
    def start_agent(opts) do
      {:ok,
       %{
         agent_id: "bc-q",
         run: %AgentRun{
           id: "run-q",
           cursor_agent_id: "bc-q",
           prompt: opts[:prompt],
           status: :finished,
           result_summary: "queued start"
         }
       }}
    end

    def get_status(_agent, "run-q") do
      {:ok,
       %AgentRun{
         id: "run-q",
         cursor_agent_id: "bc-q",
         prompt: "",
         status: :finished,
         result_summary: "queued start"
       }}
    end

    def get_status(_agent, "run-q2") do
      {:ok,
       %AgentRun{
         id: "run-q2",
         cursor_agent_id: "bc-q",
         prompt: "",
         status: :finished,
         result_summary: "queued polled"
       }}
    end

    def send_followup(_agent, _prompt, _opts) do
      Process.put(:saw_queued_followup, true)
      {:ok, :queued}
    end

    def latest_run(_agent) do
      if Process.get(:saw_queued_followup) do
        {:ok,
         %AgentRun{
           id: "run-q2",
           cursor_agent_id: "bc-q",
           prompt: "",
           status: :running
         }}
      else
        {:ok,
         %AgentRun{
           id: "run-q",
           cursor_agent_id: "bc-q",
           prompt: "",
           status: :finished,
           result_summary: "queued start"
         }}
      end
    end
  end

  defmodule SteerNilAfterIdleCursor do
    def start_agent(opts) do
      {:ok,
       %{
         agent_id: "bc-s",
         run: %AgentRun{
           id: "run-s",
           cursor_agent_id: "bc-s",
           prompt: opts[:prompt],
           status: :finished,
           result_summary: "steer start"
         }
       }}
    end

    def get_status(_agent, "run-s") do
      {:ok,
       %AgentRun{
         id: "run-s",
         cursor_agent_id: "bc-s",
         prompt: "",
         status: :finished,
         result_summary: "steer start"
       }}
    end

    def get_status(_agent, "run-s2") do
      {:ok,
       %AgentRun{
         id: "run-s2",
         cursor_agent_id: "bc-s",
         prompt: "",
         status: :finished,
         result_summary: "steer polled"
       }}
    end

    def send_followup(_agent, _prompt, _opts) do
      Process.put(:saw_steer_followup, true)
      {:ok, {:steered, nil}}
    end

    def latest_run(_agent) do
      if Process.get(:saw_steer_followup) do
        {:ok,
         %AgentRun{
           id: "run-s2",
           cursor_agent_id: "bc-s",
           prompt: "",
           status: :running
         }}
      else
        {:ok,
         %AgentRun{
           id: "run-s",
           cursor_agent_id: "bc-s",
           prompt: "",
           status: :finished,
           result_summary: "steer start"
         }}
      end
    end
  end

  setup do
    FakeChannel.reset()
    FakeCursor.reset()

    FakeCursor.script_next_run([
      {:running, nil},
      {:finished, "patched the flaky test"}
    ])

    :ok
  end

  test "inbound message starts fake cursor agent and replies on the channel" do
    message =
      Message.new(
        id: "msg-1",
        direction: :inbound,
        thread_id: "chat-42",
        text: "fix the flaky test",
        inserted_at: DateTime.utc_now() |> DateTime.truncate(:second)
      )

    :ok = Orchestrator.handle_inbound(message)
    assert :ok = Orchestrator.await_idle("chat-42", 2_000)

    outbound = FakeChannel.outbound()

    assert [%{thread_id: "chat-42", text: "patched the flaky test", direction: :outbound}] =
             outbound

    session = Orchestrator.get_session("chat-42")
    assert session.status == :awaiting_user
    assert is_binary(session.cursor_agent_id)
  end

  test "running session sends followup instead of starting a new agent" do
    {:ok, orch} =
      start_supervised(
        {Orchestrator,
         name: :luminite_orch_followup,
         channel: FakeChannel,
         cursor: FakeCursor,
         poll_interval_ms: 5}
      )

    FakeCursor.script_next_run([{:running, nil}])

    first =
      Message.new(
        id: "msg-a",
        direction: :inbound,
        thread_id: "chat-follow",
        text: "start work",
        inserted_at: DateTime.utc_now() |> DateTime.truncate(:second)
      )

    :ok = Orchestrator.handle_inbound(first, orch)
    Process.sleep(20)

    session = Orchestrator.get_session("chat-follow", orch)
    assert session.status == :running
    agent_id = session.cursor_agent_id

    FakeCursor.script_next_run([{:finished, "followup complete"}])

    second =
      Message.new(
        id: "msg-b",
        direction: :inbound,
        thread_id: "chat-follow",
        text: "also add logging",
        inserted_at: DateTime.utc_now() |> DateTime.truncate(:second)
      )

    :ok = Orchestrator.handle_inbound(second, orch)
    assert :ok = Orchestrator.await_idle("chat-follow", 2_000, orch)

    session = Orchestrator.get_session("chat-follow", orch)
    assert session.cursor_agent_id == agent_id
    assert Enum.any?(FakeChannel.outbound(), &(&1.text == "followup complete"))
  end

  test "stale poll is ignored and 409 never leaves running without a poll" do
    {:ok, orch} =
      start_supervised(
        {Orchestrator,
         name: :luminite_orch_stale,
         channel: FakeChannel,
         cursor: StaleBusyCursor,
         poll_interval_ms: 20}
      )

    first =
      Message.new(
        id: "msg-s",
        direction: :inbound,
        thread_id: "chat-stale",
        text: "start",
        inserted_at: DateTime.utc_now() |> DateTime.truncate(:second)
      )

    :ok = Orchestrator.handle_inbound(first, orch)
    Process.sleep(15)

    session = Orchestrator.get_session("chat-stale", orch)
    assert session.status == :running
    assert session.current_run_id == "run-1"

    send(orch, {:poll, "chat-stale", "run-stale", "bc-1"})
    Process.sleep(15)

    refute Enum.any?(FakeChannel.outbound(), &(&1.text == "stale result"))
    session = Orchestrator.get_session("chat-stale", orch)
    assert session.status == :running
    assert session.current_run_id == "run-1"

    second =
      Message.new(
        id: "msg-busy",
        direction: :inbound,
        thread_id: "chat-stale",
        text: "nudge",
        inserted_at: DateTime.utc_now() |> DateTime.truncate(:second)
      )

    :ok = Orchestrator.handle_inbound(second, orch)
    Process.sleep(15)

    session = Orchestrator.get_session("chat-stale", orch)
    assert session.status == :running
    assert session.current_run_id == "run-1"
    assert session.pending_prompt == "nudge"
    refute Enum.any?(FakeChannel.outbound(), &String.contains?(&1.text, "409"))

    {:ok, orch2} =
      start_supervised(
        {Orchestrator,
         name: :luminite_orch_idle_busy,
         channel: FakeChannel,
         cursor: IdleBusyCursor,
         poll_interval_ms: 5}
      )

    done =
      Message.new(
        id: "msg-d",
        direction: :inbound,
        thread_id: "chat-idle-busy",
        text: "first",
        inserted_at: DateTime.utc_now() |> DateTime.truncate(:second)
      )

    :ok = Orchestrator.handle_inbound(done, orch2)
    assert :ok = Orchestrator.await_idle("chat-idle-busy", 2_000, orch2)

    session = Orchestrator.get_session("chat-idle-busy", orch2)
    assert session.status == :awaiting_user
    assert session.current_run_id == nil

    nudge =
      Message.new(
        id: "msg-n",
        direction: :inbound,
        thread_id: "chat-idle-busy",
        text: "again",
        inserted_at: DateTime.utc_now() |> DateTime.truncate(:second)
      )

    :ok = Orchestrator.handle_inbound(nudge, orch2)
    Process.sleep(20)

    session = Orchestrator.get_session("chat-idle-busy", orch2)
    assert session.status == :idle
    assert session.current_run_id == nil

    assert_followup_polls(
      :luminite_orch_queued,
      QueuedAfterIdleCursor,
      "chat-queued",
      "queued polled"
    )

    assert_followup_polls(
      :luminite_orch_steer_nil,
      SteerNilAfterIdleCursor,
      "chat-steer",
      "steer polled"
    )
  end

  defp assert_followup_polls(name, cursor, thread_id, reply) do
    {:ok, orch} =
      start_supervised(
        {Orchestrator, name: name, channel: FakeChannel, cursor: cursor, poll_interval_ms: 5}
      )

    :ok =
      Orchestrator.handle_inbound(
        Message.new(
          id: thread_id <> "-1",
          direction: :inbound,
          thread_id: thread_id,
          text: "start",
          inserted_at: DateTime.utc_now() |> DateTime.truncate(:second)
        ),
        orch
      )

    assert :ok = Orchestrator.await_idle(thread_id, 2_000, orch)
    session = Orchestrator.get_session(thread_id, orch)
    assert session.status == :awaiting_user
    assert session.current_run_id == nil

    :ok =
      Orchestrator.handle_inbound(
        Message.new(
          id: thread_id <> "-2",
          direction: :inbound,
          thread_id: thread_id,
          text: "follow",
          inserted_at: DateTime.utc_now() |> DateTime.truncate(:second)
        ),
        orch
      )

    assert :ok = Orchestrator.await_idle(thread_id, 2_000, orch)
    session = Orchestrator.get_session(thread_id, orch)
    assert session.status == :awaiting_user
    assert session.current_run_id == nil
    assert Enum.any?(FakeChannel.outbound(), &(&1.thread_id == thread_id and &1.text == reply))
  end
end
