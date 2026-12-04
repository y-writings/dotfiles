"""Mirror each Zed herdr session's agent state in its outer terminal title."""

import argparse
from dataclasses import dataclass
from datetime import datetime
import json
import logging
from pathlib import Path
import signal
import socket
import stat
import tempfile
from threading import Event
import time
import unicodedata


POLL_INTERVAL = 1.0
FRAME_INTERVAL = 0.2
SOCKET_TIMEOUT = 0.2
SPINNER = "⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏"
MAX_TITLE_LENGTH = 200  # herdr's outer-title API limit
UNSYNCED = object()


def request(path, method, result_type, **params):
    message = {"id": "title-sync", "method": method, "params": params}
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
        client.settimeout(SOCKET_TIMEOUT)
        client.connect(str(path))
        client.sendall((json.dumps(message) + "\n").encode())
        with client.makefile("rb") as stream:
            response = json.loads(stream.readline())
    result = response.get("result", {}) if isinstance(response, dict) else {}
    if not isinstance(result, dict) or result.get("type") != result_type:
        raise ValueError(f"{method}: unexpected API response")
    return result


def socket_identity(path):
    try:
        info = path.lstat()
    except FileNotFoundError:
        return None
    if stat.S_ISSOCK(info.st_mode):
        return [info.st_dev, info.st_ino, info.st_ctime_ns]
    return None


@dataclass(frozen=True)
class Completion:
    sequence: int
    observed_at: float
    estimated: bool

    def label(self, now):
        observed = datetime.fromtimestamp(self.observed_at)
        pattern = "%H:%M:%S" if observed.date() == now.date() else "%m/%d %H:%M"
        return ("~" if self.estimated else "") + observed.strftime(pattern)


def summarize(agents, previous, observed_at, estimated):
    running = blocked = 0
    completions = {}
    for terminal, agent in {agent["terminal_id"]: agent for agent in agents}.items():
        status = agent["agent_status"]
        running += status == "working"
        blocked += status == "blocked"
        sequence = agent.get("completion_seq")
        if (
            status in {"idle", "done"}
            and type(sequence) is int
            and sequence > 0
            and sequence == agent.get("state_change_seq")
        ):
            saved = previous.get(terminal)
            completions[terminal] = (
                saved
                if saved and saved.sequence == sequence
                else Completion(sequence, observed_at, estimated)
            )
    return running, blocked, completions


def render_title(base, running, blocked, completion, now, frame):
    if blocked:
        symbol = "!"
        detail = "Blocked" if blocked == 1 else f"{blocked} blocked"
        if running:
            detail += f" · {running} running"
    elif running:
        symbol = SPINNER[frame % len(SPINNER)]
        detail = f"{running} running"
    elif completion:
        symbol, detail = "✓", completion.label(now)
    else:
        return None
    suffix = f" · {detail}"
    base = "".join(char for char in base if unicodedata.category(char) != "Cc")
    return f"{symbol} {base[:MAX_TITLE_LENGTH - len(suffix) - 2]}{suffix}"


def load_completions(path, identity):
    try:
        data = json.loads(path.read_text())
        if data["socket"] == identity:
            completions = {
                terminal: Completion(*fields) for terminal, fields in data["completions"].items()
            }
            for completion in completions.values():
                if type(completion.sequence) is not int or type(completion.estimated) is not bool:
                    raise ValueError("invalid completion data")
                datetime.fromtimestamp(completion.observed_at)
            return completions
    except FileNotFoundError:
        pass
    except (ValueError, OSError, OverflowError, KeyError, AttributeError, TypeError) as error:
        logging.warning("Ignoring %s: %s", path, error)
    return {}


def save_completions(path, identity, completions):
    data = {
        "socket": identity,
        "completions": {
            terminal: [value.sequence, value.observed_at, value.estimated]
            for terminal, value in completions.items()
        },
    }
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as stream:
        temporary_path = Path(stream.name)
        try:
            json.dump(data, stream)
            stream.close()
            temporary_path.replace(path)
        finally:
            temporary_path.unlink(missing_ok=True)


class Session:
    def __init__(self, path, identity, state_dir):
        self.path = path
        self.identity = identity
        self.state_path = state_dir / f"{path.parent.name}.json"
        self.completions = load_completions(self.state_path, identity)
        self.saved_completions = self.completions
        self.last_poll = None
        self.title = UNSYNCED
        self.display = None
        self.animating = False
        self.awaiting_client = False

    def refresh(self, hostname):
        self.display = None
        self.animating = False
        self.awaiting_client = False
        try:
            agents = request(self.path, "agent.list", "agent_list")["agents"]
            observed_at = time.time()
            now = time.monotonic()
            estimated = self.last_poll is None or now - self.last_poll > 2 * POLL_INTERVAL
            running, blocked, self.completions = summarize(
                agents, self.completions, observed_at, estimated
            )
            self.last_poll = now
            self.persist()
            latest = max(self.completions.values(), key=lambda item: item.sequence, default=None)
            if running or blocked or latest:
                workspaces = request(self.path, "workspace.list", "workspace_list")["workspaces"]
                project = next((item["label"] for item in workspaces if item["focused"]), None)
                if project:
                    self.display = (f"{hostname}: {project}", running, blocked, latest)
                    self.animating = bool(running and not blocked)
        except (OSError, ValueError, KeyError, TypeError):
            self.last_poll = None

    def persist(self):
        if self.completions == self.saved_completions:
            return
        try:
            save_completions(self.state_path, self.identity, self.completions)
        except OSError as error:
            logging.warning("Could not save %s: %s", self.state_path, error)
        else:
            self.saved_completions = self.completions

    def publish(self, now, frame):
        if self.awaiting_client:
            return
        title = render_title(*self.display, now, frame) if self.display else None
        if title == self.title:
            return
        try:
            self.set_title(title)
        except (OSError, ValueError):
            self.clear()

    def set_title(self, title):
        self.title = UNSYNCED  # A missing reply may still follow an applied request.
        if socket_identity(self.path) != self.identity:
            return
        if title is None:
            request(self.path, "client.window_title.clear", "client_window_title")
        else:
            result = request(self.path, "client.window_title.set", "client_window_title", title=title)
            if result.get("reason") == "no_foreground_client":
                self.awaiting_client = True
                self.animating = False
                return
        self.title = title

    def clear(self):
        self.display = None
        self.animating = False
        if self.title is not None:
            try:
                self.set_title(None)
            except (OSError, ValueError):
                pass


def run(sessions_dir, state_dir, stop):
    state_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    hostname = socket.gethostname()
    sessions = {}
    next_poll = 0
    try:
        while not stop.is_set():
            if time.monotonic() >= next_poll:
                next_poll = time.monotonic() + POLL_INTERVAL
                paths = {
                    path: identity for path in sessions_dir.glob("zed-*/herdr.sock")
                    if not path.parent.is_symlink() and (identity := socket_identity(path))
                }
                sessions = {
                    path: sessions[path]
                    if path in sessions and sessions[path].identity == identity
                    else Session(path, identity, state_dir)
                    for path, identity in paths.items()
                }
                for session in sessions.values():
                    if stop.is_set():
                        break
                    session.refresh(hostname)
            now = datetime.now()
            frame = int(time.monotonic() / FRAME_INTERVAL)
            for session in sessions.values():
                if stop.is_set():
                    break
                session.publish(now, frame)
            delay = next_poll - time.monotonic()
            if any(session.animating for session in sessions.values()):
                delay = min(delay, (frame + 1) * FRAME_INTERVAL - time.monotonic())
            stop.wait(max(0, delay))
    finally:
        for session in sessions.values():
            session.clear()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sessions_dir", type=Path)
    parser.add_argument("state_dir", type=Path)
    args = parser.parse_args()
    stop = Event()
    for signum in (signal.SIGINT, signal.SIGTERM):
        signal.signal(signum, lambda *_: stop.set())
    run(args.sessions_dir, args.state_dir, stop)


if __name__ == "__main__":
    main()
