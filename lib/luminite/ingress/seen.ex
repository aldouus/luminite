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
    path = Keyword.get_lazy(opts, :path, &default_path/0)
    File.mkdir_p!(Path.dirname(path))
    table = Keyword.get(opts, :table, :luminite_ingress_seen)
    {:ok, table} = :dets.open_file(table, file: String.to_charlist(path), type: :set)
    state = %{table: table, ttl: Keyword.get(opts, :ttl_ms, @ttl_ms)}
    sweep(state)
    {:ok, state}
  end

  @impl true
  def terminate(_reason, state) do
    :dets.close(state.table)
  end

  @impl true
  def handle_call({:claim_all, ids}, _from, state) do
    now = System.system_time(:millisecond)
    sweep(state, now)
    ids = ids |> Enum.filter(&(is_binary(&1) and &1 != "")) |> Enum.uniq()

    reply =
      if ids == [] or Enum.any?(ids, &fresh?(&1, state.table, now)) do
        :duplicate
      else
        Enum.each(ids, &:dets.insert(state.table, {&1, now + state.ttl}))
        :dets.sync(state.table)
        :new
      end

    {:reply, reply, state}
  end

  def handle_call(:reset, _from, state) do
    :dets.delete_all_objects(state.table)
    :dets.sync(state.table)
    {:reply, :ok, state}
  end

  defp default_path do
    Path.join(:filename.basedir(:user_data, "luminite"), "ingress_seen.dets")
  end

  defp fresh?(id, table, now) do
    case :dets.lookup(table, id) do
      [{^id, exp}] when exp > now -> true
      _ -> false
    end
  end

  defp sweep(state, now \\ System.system_time(:millisecond)) do
    :dets.select_delete(state.table, [{{:"$1", :"$2"}, [{:"=<", :"$2", now}], [true]}])
  end
end
