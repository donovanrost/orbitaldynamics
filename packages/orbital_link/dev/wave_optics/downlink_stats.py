"""Estimate log SI and paired shifts from downlink moments CSV files."""

import argparse

import numpy as np


def load(path):
    data = np.loadtxt(path, delimiter=",", ndmin=2)
    if data.shape[1] not in (40, 48) or len(data) < 2:
        raise ValueError("expected multiple rows from the downlink moments option")
    return data.reshape(len(data), 2, -1, 2)


def estimates(samples):
    # Each row is a cluster of spatially correlated measurements. Linearize
    # log(E[P²]/E[P]² - 1) in both raw moments before differencing rows.
    mean, second = samples.mean(axis=0).T
    si = second / mean**2 - 1
    influence = (
        (samples[:, :, 1] - second) / mean**2
        - 2 * (samples[:, :, 0] - mean) * second / mean**3
    ) / si

    def contrasts(values):
        clear = np.array([0, 1, 1, 1, 4, 4, 4, 7, 7, 7, 10, 10])[: len(si)]
        annular = clear != np.arange(len(clear))
        return {
            "SI": values,
            "A": values[..., 1:] - values[..., :1],
            "annular/clear": (values - values[..., clear])[..., annular],
        }

    return mean, contrasts(np.log(si)), contrasts(influence)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--paired", help="same seed and pupil layout, refined grid")
    group.add_argument("--inner", action="store_true", help="compare smaller interior")
    args = parser.parse_args()
    data = load(args.base)
    other = None
    if args.inner:
        other = data[:, 1]
    if args.paired:
        other = load(args.paired)[:, 0]
        n = min(len(data), len(other))
        data, other = data[:n], other[:n]
    mean, values, influence = estimates(data[:, 0])
    print("draws", len(data), "mean power", mean)
    if other is not None:
        target, refined, paired = estimates(other)
        print("comparison mean power", target)
        for key in values:
            values[key] = refined[key] - values[key]
            influence[key] = paired[key] - influence[key]
    for key, value in values.items():
        error = influence[key].std(axis=0, ddof=1) / np.sqrt(len(data))
        print(
            key,
            "log shift" if other is not None else "estimate",
            value if other is not None else np.exp(value),
        )
        print("two log SE", 2 * error)


if __name__ == "__main__":
    main()
