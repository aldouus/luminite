defmodule Luminite.Message do
  @moduledoc false

  @type direction :: :inbound | :outbound
  @type media :: [%{url: String.t(), content_type: String.t() | nil}]

  @type t :: %__MODULE__{
          id: String.t(),
          direction: direction(),
          thread_id: String.t(),
          text: String.t(),
          media: media(),
          provider_refs: map(),
          inserted_at: DateTime.t()
        }

  @enforce_keys [:id, :direction, :thread_id, :text, :inserted_at]
  defstruct id: nil,
            direction: nil,
            thread_id: nil,
            text: "",
            media: [],
            provider_refs: %{},
            inserted_at: nil

  @spec new(keyword()) :: t()
  def new(attrs) when is_list(attrs) do
    attrs
    |> Map.new()
    |> then(&struct!(__MODULE__, &1))
  end
end
