defmodule Luminite.Ingress.Seen do
  @moduledoc false

  use GenServer

  @ttl_ms 30 * 60 * 1000

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  @spec claim_all([String.t()], GenServer.server()) :: :new | :duplicate
  def claim_all(ids, server \\ __MODULE__) when is_list(ids) do
    GenServer.call(server, {:claim_all, ids})
  end

  @spec reset(GenServer.server()) :: :ok
  def reset(server \\ __MODULE__) do
    GenServer.call(server, :reset)
  end

  @impl true
  def init(opts) do
    table = :ets.new(:luminite_ingress_seen, [:set, :private])
    {:ok, %{table: table, ttl: Keyword.get(opts, :ttl_ms, @ttl_ms)}}
  end

  @impl true
  def handle_call({:claim_all, ids}, _from, state) do
    now = System.monotonic_time(:millisecond)
    sweep(state.table, now)
    ids = ids |> Enum.filter(&(is_binary(&1) and &1 != "")) |> Enum.uniq()

    reply =
      if ids == [] or Enum.any?(ids, &fresh?(&1, state.table, now)) do
        :duplicate
      else
        Enum.each(ids, &:ets.insert(state.table, {&1, now + state.ttl}))
        :new
      end

    {:reply, reply, state}
  end

  def handle_call(:reset, _from, state) do
    :ets.delete_all_objects(state.table)
    {:reply, :ok, state}
  end

  defp fresh?(id, table, now) do
    case :ets.lookup(table, id) do
      [{^id, exp}] when exp > now -> true
      _ -> false
    end
  end

  defp sweep(table, now) do
    :ets.select_delete(table, [{{:"$1", :"$2"}, [{:"=<", :"$2", now}], [true]}])
  end
end
