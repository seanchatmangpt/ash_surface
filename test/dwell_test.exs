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

  describe "exact TTL boundary (300_000 ms)" do
    test "age == ttl is still ok, ttl + 1 is expired" do
      t = Dwell.issue("a", @secret, 1_000)
      assert Dwell.verify(t, @secret, 1_000 + 300_000, 1_500) == :ok
      assert Dwell.verify(t, @secret, 1_000 + 300_001, 1_500) == {:error, :expired}
    end

    test "age == min_dwell is ok, min_dwell - 1 is too_fast" do
      t = Dwell.issue("a", @secret, 1_000)
      assert Dwell.verify(t, @secret, 1_000 + 1_500, 1_500) == :ok
      assert Dwell.verify(t, @secret, 1_000 + 1_499, 1_500) == {:error, :too_fast}
    end

    test "min_dwell 0 accepts age 0" do
      t = Dwell.issue("a", @secret, 1_000)
      assert Dwell.verify(t, @secret, 1_000, 0) == :ok
    end

    test "expired takes precedence over too_fast when min_dwell exceeds ttl" do
      t = Dwell.issue("a", @secret, 1_000)
      assert Dwell.verify(t, @secret, 1_000 + 300_001, 400_000) == {:error, :expired}
      assert Dwell.verify(t, @secret, 1_000 + 300_000, 400_000) == {:error, :too_fast}
    end
  end

  describe "replay and ordering" do
    test "stateless: the same token verifies ok repeatedly within the window" do
      t = Dwell.issue("a", @secret, 1_000)
      assert Dwell.verify(t, @secret, 5_000, 1_500) == :ok
      assert Dwell.verify(t, @secret, 5_000, 1_500) == :ok
      assert Dwell.verify(t, @secret, 6_000, 1_500) == :ok
    end

    test "replay after expiry is rejected even though it verified earlier" do
      t = Dwell.issue("a", @secret, 1_000)
      assert Dwell.verify(t, @secret, 5_000, 1_500) == :ok
      assert Dwell.verify(t, @secret, 1_000 + 300_001, 1_500) == {:error, :expired}
    end

    test "clock earlier than issue time (negative age) is too_fast" do
      t = Dwell.issue("a", @secret, 10_000)
      assert Dwell.verify(t, @secret, 9_000, 0) == {:error, :too_fast}
      assert Dwell.verify(t, @secret, 9_000, 1_500) == {:error, :too_fast}
    end

    test "tokens are bound to their issue time: swapping in another token's time is forged" do
      t1 = Dwell.issue("a", @secret, 1_000)
      t2 = Dwell.issue("a", @secret, 100_000)
      [v, _ms1, id, sig1] = String.split(t1, ".")
      [_, ms2, _, _] = String.split(t2, ".")
      spliced = Enum.join([v, ms2, id, sig1], ".")
      assert Dwell.verify(spliced, @secret, 200_000, 1_500) == {:error, :forged}
    end

    test "token for one action id does not verify with another id's segment" do
      ta = Dwell.issue("a", @secret, 1_000)
      tb = Dwell.issue("b", @secret, 1_000)
      [v, ms, _id, sig] = String.split(ta, ".")
      [_, _, idb, _] = String.split(tb, ".")

      assert Dwell.verify(Enum.join([v, ms, idb, sig], "."), @secret, 5_000, 1_500) ==
               {:error, :forged}
    end

    test "truncated, uppercased, extended signature and extra segment are forged" do
      t = Dwell.issue("a", @secret, 1_000)
      [v, ms, id, sig] = String.split(t, ".")
      join = &Enum.join(&1, ".")

      assert Dwell.verify(join.([v, ms, id, binary_part(sig, 0, 63)]), @secret, 5_000, 0) ==
               {:error, :forged}

      assert Dwell.verify(join.([v, ms, id, String.upcase(sig)]), @secret, 5_000, 0) ==
               {:error, :forged}

      assert Dwell.verify(join.([v, ms, id, sig <> "0"]), @secret, 5_000, 0) == {:error, :forged}
      assert Dwell.verify(t <> ".x", @secret, 5_000, 0) == {:error, :forged}
    end

    test "non-binary token is forged" do
      assert Dwell.verify(nil, @secret, 5_000, 0) == {:error, :forged}
    end
  end
end
