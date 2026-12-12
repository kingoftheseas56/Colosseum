import os
import sys

# A cold preparation preview should also leave no bytecode or optional Git locks.
if "prepare" in sys.argv[1:] and "--run" not in sys.argv[1:]:
    sys.dont_write_bytecode = True
    os.environ["GIT_OPTIONAL_LOCKS"] = "0"

from colosseum_cli import main
from harness.task_view import compact_cli, project_task_context


if __name__ == "__main__":
    raise SystemExit(compact_cli(main, project_task_context))
