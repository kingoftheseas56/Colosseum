from colosseum_cli import main
from harness.task_view import compact_cli, project_task_context


if __name__ == "__main__":
    raise SystemExit(compact_cli(main, project_task_context))
