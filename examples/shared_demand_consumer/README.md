# Shared site demand

Run `tools/check_rust_consumers` from the repository root. Add `--git` to
pin the current commit instead of using paths. After local provisioning
the example runs offline with only the scheduling library.

Three spacecraft compete for ten seconds of red service at priority two
and eight seconds of blue at priority one. Changing sites requires two
seconds. Each visit costs one image token. The application independently
enumerates all 64 subsets for zero, one and two tokens per spacecraft.
With two tokens A can switch at exactly eight seconds, B earns four of
its six red seconds and C supplies two blue seconds. The score is 26.

Seven extra red windows cross the joint limit. With one token per asset,
A's route loses five visits in the capacity fit. B covers the remaining
four red seconds and C delivers two blue seconds. The example checks the
individual credits, remaining service and exhausted balances. This
asset-ordered result has no fleet optimality guarantee.
