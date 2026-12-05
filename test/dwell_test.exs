defmodule AshSurface.DwellTest do
  use ExUnit.Case, async: true
  alias AshSurface.Dwell

  @secret "s3cret"

  test "ok after min dwell" do
    t = Dwell.issue("a.b.c", @secret, 1_000)
    assert Dwell.verify(t, @secret, 2_500, 1_500) == :ok
  end

  test "too fast" do
    t = Dwell.issue("a", @secret, 1_000)
    assert Dwell.verify(t, @secret, 1_100, 1_500) == {:error, :too_fast}
  end

  test "expired" do
    t = Dwell.issue("a", @secret, 1_000)
    assert Dwell.verify(t, @secret, 1_000 + 400_000, 1_500) == {:error, :expired}
  end

  test "forged: wrong secret, tampered time, garbage" do
    t = Dwell.issue("a", @secret, 1_000)
    assert Dwell.verify(t, "other", 5_000, 1_500) == {:error, :forged}
    [v, _ms, id, sig] = String.split(t, ".")
    assert Dwell.verify(Enum.join([v, "0", id, sig], "."), @secret, 5_000, 1_500) ==
             {:error, :forged}
    assert Dwell.verify("garbage", @secret, 5_000, 1_500) == {:error, :forged}
  end
end
