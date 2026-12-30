#!/usr/bin/env python3
"""Compares this crate's numbers with the original EMBER2024 code, file by file.

  compare.py EMBER2024/src BMC_GUARD FILE...      needs pefile, scikit-learn, signify
Prints which groups of numbers differ, and in how many files."""
import collections, contextlib, io, subprocess, sys, types
from concurrent.futures import ProcessPoolExecutor
import numpy as np
sys.path.insert(0, sys.argv[1])
sys.modules["thrember"] = types.ModuleType("thrember")        # skip its __init__, which wants the training tools
sys.modules["thrember"].__path__ = [sys.argv[1] + "/thrember"]
from thrember.features import PEFeatureExtractor

GROUPS = PEFeatureExtractor()
def one(f):
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            want = GROUPS.feature_vector(open(f, "rb").read())
    except Exception as e:
        return f, None, repr(e)[:90]
    have = np.array(subprocess.run([sys.argv[2], "numbers", f], capture_output=True, text=True).stdout.split(), dtype=np.float32)
    if have.shape != want.shape:
        return f, None, f"sizes {have.shape} {want.shape}"
    return f, [i for i in np.flatnonzero(~np.isclose(have, want, rtol=1e-4, atol=1e-4))], (have, want)

if __name__ == "__main__":
    count, example, same = collections.Counter(), {}, 0
    names = [(g.name, i) for g in GROUPS.features for i in range(g.dim)]
    with ProcessPoolExecutor() as pool:
        for f, off, extra in pool.map(one, sys.argv[3:]):
            if off is None:
                count["original failed: " + extra] += 1
                continue
            same += not off
            for i in off:
                count[names[i]] += 1
                example.setdefault(names[i], (f, float(extra[0][i]), float(extra[1][i])))
    print(f"{same} of {len(sys.argv) - 3} files give the same numbers")
    for k, n in count.most_common(25):
        print(n, k, *example.get(k, ()))
