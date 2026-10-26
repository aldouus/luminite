defmodule Luminite.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children =
      [
        fake_child(Luminite.Channel.Fake, Application.get_env(:luminite, :channel)),
        fake_child(Luminite.Cursor.Fake, Application.get_env(:luminite, :cursor_client)),
        Luminite.Ingress.Seen,
        http_child(),
        Luminite.Orchestrator
      ]
      |> Enum.reject(&is_nil/1)

    opts = [strategy: :one_for_one, name: Luminite.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp fake_child(mod, mod), do: {mod, []}
  defp fake_child(_, _), do: nil

  defp http_child do
    case Application.get_env(:luminite, :http, :disabled) do
      opts when is_list(opts) ->
        {Bandit, plug: Luminite.Ingress, port: Keyword.get(opts, :port, 4000), ip: {0, 0, 0, 0}}

      _ ->
        nil
    end
  end
end
