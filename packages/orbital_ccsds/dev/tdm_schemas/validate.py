"""Verify unqualified NDM XML with pinned public SANA master schemas."""
import argparse
import hashlib
from pathlib import Path
import subprocess
import tempfile
from urllib.request import urlopen

REGISTRY = "https://sanaregistry.org/r/ndmxml_unqualified/"
LOCK = Path(__file__).with_name("schemas.sha256")


def validate(master, inputs):
    for source in inputs:
        subprocess.run(["xmllint", "--nonet", "--noout", "--schema", str(master), source],
                       check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("xml", nargs="+", help="NDM XML files compatible with the selected masters")
    parser.add_argument("--v1-master", type=Path, help="Local NDM/XML 1.0 master with its includes")
    parser.add_argument("--master-version", choices=["2.0.0", "3.0.0", "4.0.0"], action="append",
                        help="Select one or more compatible NDM/XML editions")
    args = parser.parse_args()
    if args.v1_master:
        validate(args.v1_master, args.xml)
        return
    with tempfile.TemporaryDirectory() as work:
        root = Path(work)
        for row in LOCK.read_text().splitlines():
            digest, name = row.split()
            if args.master_version and name.split("-")[1] not in args.master_version:
                continue
            with urlopen(REGISTRY + name, timeout=30) as response:
                data = response.read()
            if hashlib.sha256(data).hexdigest() != digest:
                raise ValueError(f"Schema digest mismatch for {name}")
            (root / name).write_bytes(data)
        for master in sorted(root.glob("*-master-*.xsd")):
            validate(master, args.xml)


if __name__ == "__main__":
    main()
