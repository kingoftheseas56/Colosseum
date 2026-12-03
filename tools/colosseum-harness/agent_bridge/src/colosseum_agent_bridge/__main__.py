from __future__ import annotations

import argparse
import sys
from collections.abc import Sequence

from mcp.server.transport_security import TransportSecuritySettings

from .backend import (
    BackendError,
    JsonCliBackend,
    command_prefix_from_env,
    timeout_from_env,
)
from .server import build_server


def parse_args(argv: Sequence[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Colosseum semantic MCP bridge. HTTP is always read-only."
    )
    parser.add_argument("--transport", choices=("stdio", "streamable-http"), default="stdio")
    parser.add_argument("--host", choices=("127.0.0.1", "::1", "localhost"), default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--read-only", action="store_true",
                        help="Also enforce read-only policy on a stdio connection.")
    args = parser.parse_args(argv)
    if not 1 <= args.port <= 65535:
        parser.error("--port must be between 1 and 65535")
    return args


def http_options(host: str, port: int) -> dict[str, object]:
    """Keep the listening socket and Host/Origin policy on loopback."""
    if host not in ("127.0.0.1", "::1", "localhost"):
        raise ValueError("HTTP bridge must bind to loopback")
    if not 1 <= port <= 65535:
        raise ValueError("HTTP port must be between 1 and 65535")
    authorities = [f"127.0.0.1:{port}", f"localhost:{port}", f"[::1]:{port}"]
    return {
        "host": host,
        "port": port,
        "streamable_http_path": "/mcp",
        "json_response": True,
        "stateless_http": True,
        "max_request_body_size": 65536,
        "transport_security": TransportSecuritySettings(
            enable_dns_rebinding_protection=True,
            allowed_hosts=authorities,
            allowed_origins=[f"http://{authority}" for authority in authorities],
        ),
    }


def main(argv: Sequence[str] | None = None) -> None:
    args = parse_args(argv)
    read_only = args.read_only or args.transport == "streamable-http"
    try:
        backend = JsonCliBackend(
            command_prefix=command_prefix_from_env(),
            timeout_seconds=timeout_from_env(),
            read_only=read_only,
        )
    except BackendError as exc:
        print(f"colosseum-agent-bridge: {exc}", file=sys.stderr)
        raise SystemExit(2) from exc

    server = build_server(backend, read_only=read_only)
    if args.transport == "streamable-http":
        print(
            f"colosseum-agent-bridge: read-only http://{args.host}:{args.port}/mcp; "
            "test, journey and verify are dry-run only",
            file=sys.stderr,
        )
        server.run("streamable-http", **http_options(args.host, args.port))
    else:
        server.run("stdio")


if __name__ == "__main__":
    main()
