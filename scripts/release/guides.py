"""Check that every guide installs the same version, or write a new one: guides.py [--write] VERSION."""
from pathlib import Path
import re
import subprocess
import sys

NUMBER = r"\d+\.\d+\.\d+"
CITED = re.compile(rf"(?:releases/(?:tag|download)/|\brelease |exact: \"|winkVersion=|wink-transfer(?:-android|-web)?[:-])({NUMBER})")


def main(arguments):
    write = arguments[:1] == ["--write"]
    version = arguments[-1] if arguments else ""
    if len(arguments) != 1 + write or not re.fullmatch(NUMBER, version):
        raise SystemExit(__doc__)
    names = subprocess.run(["git", "ls-files", "*.md"], check=True, capture_output=True, text=True).stdout.split("\n")
    found, others = 0, []
    for name in filter(None, names):
        text = Path(name).read_text()
        for match in CITED.finditer(text):
            found += 1
            if match[1] != version:
                others.append(f"{name}:{text.count(chr(10), 0, match.start()) + 1}: {match[0]}")
        if write:
            Path(name).write_text(CITED.sub(lambda match: match[0][:-len(match[1])] + version, text))
    if not found:
        raise SystemExit("No guide says which version to install")
    if others and not write:
        raise SystemExit(f"These do not say {version}. Run guides.py --write {version}:\n" + "\n".join(others))


main(sys.argv[1:])
