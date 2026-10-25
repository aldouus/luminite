defmodule Luminite.Channel.IMessage.Signature do
  @moduledoc false

  @skew_seconds 300

  @spec verify(binary(), [{String.t(), String.t()}], binary(), integer()) :: :ok | :error
  def verify(raw, headers, secret, now \\ System.system_time(:second))
      when is_binary(raw) and is_binary(secret) and is_list(headers) do
    id = header(headers, "webhook-id")
    ts = header(headers, "webhook-timestamp") || header(headers, "x-webhook-timestamp")
    signature = header(headers, "webhook-signature")
    legacy = header(headers, "x-webhook-signature")

    with {:ok, ts_int} <- parse_ts(ts),
         true <- abs(now - ts_int) <= @skew_seconds,
         true <- standard?(id, ts, raw, signature, secret) or legacy?(raw, legacy, secret) do
      :ok
    else
      _ -> :error
    end
  end

  defp standard?(id, ts, raw, signature, secret)
       when is_binary(id) and id != "" and is_binary(ts) and is_binary(signature) do
    expected =
      :crypto.mac(:hmac, :sha256, hmac_key(secret), id <> "." <> ts <> "." <> raw)
      |> Base.encode64()

    signature
    |> String.split(" ", trim: true)
    |> Enum.any?(fn part ->
      case String.split(part, ",", parts: 2) do
        ["v1", sig] -> same?(sig, expected)
        _ -> false
      end
    end)
  end

  defp standard?(_, _, _, _, _), do: false

  defp legacy?(raw, signature, secret) when is_binary(signature) do
    hex =
      :crypto.mac(:hmac, :sha256, hmac_key(secret), raw)
      |> Base.encode16(case: :lower)

    presented =
      signature
      |> String.trim()
      |> String.downcase()
      |> String.replace_prefix("sha256=", "")

    same?(presented, hex)
  end

  defp legacy?(_, _, _), do: false

  defp hmac_key(secret) do
    raw = String.replace_prefix(secret, "whsec_", "")

    case Base.decode64(raw) do
      {:ok, key} when byte_size(key) > 0 -> key
      _ -> secret
    end
  end

  defp parse_ts(ts) when is_binary(ts) do
    case Integer.parse(ts) do
      {int, ""} -> {:ok, int}
      _ -> :error
    end
  end

  defp parse_ts(_), do: :error

  defp header(headers, name) do
    Enum.find_value(headers, fn
      {^name, value} -> value
      _ -> nil
    end)
  end

  defp same?(a, b) when is_binary(a) and is_binary(b) and byte_size(a) == byte_size(b) do
    Plug.Crypto.secure_compare(a, b)
  end

  defp same?(_, _), do: false
end
