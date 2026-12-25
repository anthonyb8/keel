"""imports.py <CLAUDE.md> <file>: exits 0 when Claude Code, loading the first,
imports the second.

An import is an @path at a line's start or after a space, outside code and
comments. A case this misses costs a second copy of the file, never its loss.
"""

import re
import sys
from pathlib import Path

NOT_READ = re.compile(
    r"^[ \t]*(?P<fence>```+|~~~+).*?(?:^[ \t]*(?P=fence)|\Z)"
    r"|<!--.*?(?:-->|\Z)"
    r"|(?P<ticks>`+)(?!`).*?(?<!`)(?P=ticks)(?!`)",
    re.MULTILINE | re.DOTALL,
)


def imports(main: Path, target: Path) -> bool:
    text = NOT_READ.sub("`", main.read_text(errors="replace"))
    for named in re.findall(r"(?:^|\s)@(\S+)", text):
        path = main.parent / Path(named).expanduser()
        if path.is_file() and path.samefile(target):
            return True
    return False


if __name__ == "__main__":
    main_file, target_file = Path(sys.argv[1]), Path(sys.argv[2])
    sys.exit(0 if main_file.is_file() and imports(main_file, target_file) else 1)
