defmodule Luminite.OrchestratorTest do
  use ExUnit.Case, async: false

  alias Luminite.Channel.Fake, as: FakeChannel
  alias Luminite.Cursor.Fake, as: FakeCursor
  alias Luminite.Message
  alias Luminite.Orchestrator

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
end
