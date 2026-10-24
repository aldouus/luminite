defmodule Luminite.Cursor.HTTP do
  @moduledoc """
  Cursor Cloud Agents API v1 client (`POST/GET /v1/agents`, follow-up runs).
  """

  @behaviour Luminite.Cursor.Client

  require Logger

  alias Luminite.AgentRun

  @impl true
  def start_agent(opts) do
    prompt = Keyword.fetch!(opts, :prompt)
    repo_url = Keyword.fetch!(opts, :repo_url)
    repo_ref = Keyword.get(opts, :repo_ref, "main")

    body = %{
      prompt: %{text: prompt},
      repos: [%{url: repo_url, startingRef: repo_ref}]
    }

    case request(:post, "/v1/agents", json: body) do
      {:ok, %{"agent" => agent, "run" => run}} ->
        {:ok, %{agent_id: Map.fetch!(agent, "id"), run: to_run(run, prompt)}}

      {:ok, other} ->
        {:error, {:unexpected_response, other}}

      {:error, _} = error ->
        error
    end
  end

  @impl true
  def get_status(agent_id, run_id) do
    case request(:get, "/v1/agents/#{agent_id}/runs/#{run_id}") do
      {:ok, body} when is_map(body) -> {:ok, to_run(body, "")}
      {:error, _} = error -> error
    end
  end

  @impl true
  def send_followup(agent_id, prompt, opts \\ []) do
    body = %{prompt: %{text: prompt}}

    body =
      case Keyword.get(opts, :delivery) do
        nil -> body
        delivery -> Map.put(body, :delivery, delivery)
      end

    case request(:post, "/v1/agents/#{agent_id}/runs", json: body) do
      {:ok, %{"run" => run}} ->
        {:ok, to_run(run, prompt)}

      {:ok, %{"delivery" => "queued"}} ->
        {:ok, :queued}

      {:ok, %{"delivery" => "steered"} = body} ->
        {:ok, {:steered, body["runId"] || body["run_id"]}}

      {:ok, other} ->
        {:error, {:unexpected_response, other}}

      {:error, _} = error ->
        error
    end
  end

  @impl true
  def latest_run(agent_id) do
    case request(:get, "/v1/agents/#{agent_id}/runs", params: [limit: 1]) do
      {:ok, %{"items" => [run | _]}} when is_map(run) -> {:ok, to_run(run, "")}
      {:ok, %{"runs" => [run | _]}} when is_map(run) -> {:ok, to_run(run, "")}
      {:ok, [run | _]} when is_map(run) -> {:ok, to_run(run, "")}
      {:ok, other} -> {:error, {:unexpected_response, other}}
      {:error, _} = error -> error
    end
  end

  defp request(method, path, opts \\ []) do
    base = Application.fetch_env!(:luminite, :cursor_api_base)
    api_key = Application.fetch_env!(:luminite, :cursor_api_key)
    req = Application.get_env(:luminite, :req_module, Req)

    case req.request(
           [
             method: method,
             url: base <> path,
             auth: {:basic, api_key <> ":"}
           ] ++ opts
         ) do
      {:ok, %{status: status, body: body}} when status in 200..299 ->
        {:ok, body}

      {:ok, %{status: status, body: body}} ->
        {:error, {:http_error, status, body}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp to_run(body, prompt) do
    %AgentRun{
      id: Map.fetch!(body, "id"),
      cursor_agent_id: Map.fetch!(body, "agentId"),
      prompt: prompt,
      status: status_atom(Map.get(body, "status", "CREATING")),
      result_summary: Map.get(body, "result")
    }
  end

  defp status_atom("CREATING"), do: :creating
  defp status_atom("RUNNING"), do: :running
  defp status_atom("WAITING_FOR_BACKGROUND_WORK"), do: :waiting_for_background_work
  defp status_atom("IDLE"), do: :idle
  defp status_atom("FINISHED"), do: :finished
  defp status_atom("ERROR"), do: :error
  defp status_atom("CANCELLED"), do: :cancelled
  defp status_atom("EXPIRED"), do: :expired

  defp status_atom(_other) do
    Logger.warning("luminite unknown cursor run status")
    :unknown
  end
end
