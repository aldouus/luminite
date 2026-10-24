defmodule Luminite.Cursor.Fake do
  @moduledoc false

  @behaviour Luminite.Cursor.Client

  use Agent

  alias Luminite.AgentRun

  def start_link(_opts \\ []) do
    Agent.start_link(
      fn -> %{seq: 0, runs: %{}, scripts: %{}, latest: %{}, next_followups: []} end,
      name: __MODULE__
    )
  end

  @doc """
  Script poll outcomes for the next started (or followed-up) run.

  `statuses` is a list of `{status, result_summary}` tuples returned on successive
  `get_status/2` calls. The last entry is reused if polling continues.
  """
  @spec script_next_run([{atom(), String.t() | nil}]) :: :ok
  def script_next_run(statuses) when is_list(statuses) and statuses != [] do
    ensure_started()

    Agent.update(__MODULE__, fn state ->
      Map.update(state, :pending_script, statuses, fn _ -> statuses end)
    end)
  end

  @impl true
  def start_agent(opts) do
    prompt = Keyword.fetch!(opts, :prompt)
    ensure_started()

    Agent.get_and_update(__MODULE__, fn state ->
      {agent_id, run_id, state} = next_ids(state)
      script = Map.get(state, :pending_script, [{:finished, "fake agent done"}])
      run = %AgentRun{id: run_id, cursor_agent_id: agent_id, prompt: prompt, status: :creating}

      state =
        state
        |> put_in([:runs, {agent_id, run_id}], %{run: run, script: script, idx: 0})
        |> put_in([:latest, agent_id], run_id)
        |> Map.delete(:pending_script)

      {{:ok, %{agent_id: agent_id, run: run}}, state}
    end)
  end

  @impl true
  def get_status(agent_id, run_id) do
    ensure_started()

    Agent.get_and_update(__MODULE__, fn state ->
      key = {agent_id, run_id}

      case Map.get(state.runs, key) do
        nil ->
          {{:error, :not_found}, state}

        entry ->
          {status, summary} = Enum.at(entry.script, entry.idx) || List.last(entry.script)
          run = %{entry.run | status: status, result_summary: summary}
          entry = %{entry | run: run, idx: min(entry.idx + 1, length(entry.script) - 1)}
          {{:ok, run}, put_in(state, [:runs, key], entry)}
      end
    end)
  end

  @impl true
  def send_followup(agent_id, prompt, _opts \\ []) do
    ensure_started()

    Agent.get_and_update(__MODULE__, fn state ->
      case Map.get(state, :next_followups, []) do
        [reason | rest] ->
          {{:error, reason}, Map.put(state, :next_followups, rest)}

        _ ->
          {_agent_id, run_id, state} = next_ids(state, agent_id)
          script = Map.get(state, :pending_script, [{:finished, "fake followup done"}])

          run = %AgentRun{
            id: run_id,
            cursor_agent_id: agent_id,
            prompt: prompt,
            status: :creating
          }

          state =
            state
            |> put_in([:runs, {agent_id, run_id}], %{run: run, script: script, idx: 0})
            |> put_in([:latest, agent_id], run_id)
            |> Map.delete(:pending_script)

          {{:ok, run}, state}
      end
    end)
  end

  @impl true
  def latest_run(agent_id) do
    ensure_started()

    Agent.get(__MODULE__, fn state ->
      case Map.get(state.latest, agent_id) do
        nil ->
          {:error, :not_found}

        run_id ->
          case Map.get(state.runs, {agent_id, run_id}) do
            nil ->
              {:error, :not_found}

            entry ->
              {status, summary} = Enum.at(entry.script, entry.idx) || List.last(entry.script)
              {:ok, %{entry.run | status: status, result_summary: summary}}
          end
      end
    end)
  end

  @spec fail_next_followup(term()) :: :ok
  def fail_next_followup(reason) do
    ensure_started()

    Agent.update(__MODULE__, fn state ->
      Map.update(state, :next_followups, [reason], &(&1 ++ [reason]))
    end)
  end

  @spec reset() :: :ok
  def reset do
    ensure_started()

    Agent.update(__MODULE__, fn _ ->
      %{seq: 0, runs: %{}, scripts: %{}, latest: %{}, next_followups: []}
    end)
  end

  defp next_ids(state, agent_id \\ nil) do
    seq = state.seq + 1
    agent_id = agent_id || "bc-fake-#{seq}"
    run_id = "run-fake-#{seq}"
    {agent_id, run_id, %{state | seq: seq}}
  end

  defp ensure_started do
    case Process.whereis(__MODULE__) do
      nil ->
        {:ok, _} = start_link([])
        :ok

      _pid ->
        :ok
    end
  end
end
