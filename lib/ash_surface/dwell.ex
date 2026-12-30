defmodule AshSurface.Dwell do
  @moduledoc """
  Stateless server-side dwell tokens for gated confirm pages.

  Token: `v1.<issued_ms>.<base64url(action_id)>.<hex hmac-sha256>`; the MAC
  covers the first three segments. The caller supplies the clock
  (`now_ms`, a monotonic millisecond reading); no process state is kept.
  """

  @ttl_ms 300_000

  @spec issue(String.t(), binary(), integer()) :: String.t()
  def issue(action_id, secret, now_ms)
      when is_binary(action_id) and is_binary(secret) and is_integer(now_ms) do
    body = "v1.#{now_ms}.#{Base.url_encode64(action_id, padding: false)}"
    body <> "." <> mac(body, secret)
  end

  @spec verify(String.t(), binary(), integer(), non_neg_integer()) ::
          :ok | {:error, :too_fast | :expired | :forged | :invalid_args}
  def verify(token, secret, now_ms, min_dwell_ms)
      when is_binary(token) and is_binary(secret) and is_integer(now_ms) and
             is_integer(min_dwell_ms) and min_dwell_ms >= 0 do
    case String.split(token, ".") do
      ["v1", ms, id, sig] ->
        case Integer.parse(ms) do
          {issued, ""} ->
            body = "v1.#{ms}.#{id}"
            expected = mac(body, secret)

            if byte_size(expected) == byte_size(sig) and :crypto.hash_equals(expected, sig) do
              age = now_ms - issued

              cond do
                age > @ttl_ms -> {:error, :expired}
                age < min_dwell_ms -> {:error, :too_fast}
                true -> :ok
              end
            else
              {:error, :forged}
            end

          :error ->
            {:error, :forged}

          {_issued, _trailing} ->
            {:error, :forged}
        end

      parts when is_list(parts) ->
        {:error, :forged}
    end
  end

  def verify(token, secret, now_ms, min_dwell_ms)
      when not is_binary(token) and is_binary(secret) and is_integer(now_ms) and
             is_integer(min_dwell_ms) and min_dwell_ms >= 0,
      do: {:error, :forged}

  def verify(_, _, _, _), do: {:error, :invalid_args}

  defp mac(body, secret),
    do: :crypto.mac(:hmac, :sha256, secret, body) |> Base.encode16(case: :lower)
end
