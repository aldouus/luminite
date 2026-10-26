defmodule Luminite.Cursor.HTTPTest do
  use ExUnit.Case, async: true

  alias Luminite.Cursor.HTTP

  defmodule StubReq do
    def request(opts) do
      send(self(), {:req, opts})

      cond do
        opts[:method] == :post and String.ends_with?(opts[:url], "/v1/agents") ->
          {:ok,
           %{
             status: 201,
             body: %{
               "agent" => %{"id" => "bc-1"},
               "run" => %{"id" => "run-1", "agentId" => "bc-1", "status" => "CREATING"}
             }
           }}

        opts[:method] == :get ->
          {:ok,
           %{
             status: 200,
             body: %{
               "id" => "run-1",
               "agentId" => "bc-1",
               "status" => "FINISHED",
               "result" => "done"
             }
           }}

        opts[:method] == :post ->
          {:ok,
           %{
             status: 200,
             body: %{"run" => %{"id" => "run-2", "agentId" => "bc-1", "status" => "CREATING"}}
           }}
      end
    end
  end

  setup do
    Application.put_env(:luminite, :req_module, StubReq)

    on_exit(fn -> Application.delete_env(:luminite, :req_module) end)
    :ok
  end

  test "start_agent / get_status / send_followup map Cloud Agents API v1" do
    assert {:ok, %{agent_id: "bc-1", run: run}} =
             HTTP.start_agent(
               prompt: "add tests",
               repo_url: "https://github.com/example/luminite-target",
               repo_ref: "main"
             )

    assert run.id == "run-1"
    assert run.status == :creating

    assert_received {:req, opts}
    assert opts[:auth] == {:basic, "test-cursor-key:"}

    assert opts[:json][:repos] == [
             %{url: "https://github.com/example/luminite-target", startingRef: "main"}
           ]

    assert {:ok, finished} = HTTP.get_status("bc-1", "run-1")
    assert finished.status == :finished
    assert finished.result_summary == "done"

    assert {:ok, follow} = HTTP.send_followup("bc-1", "also lint")
    assert follow.id == "run-2"
    assert follow.prompt == "also lint"
  end
end
