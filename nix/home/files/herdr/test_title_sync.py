from datetime import datetime
from pathlib import Path
import socket
import tempfile
import unittest
from unittest.mock import patch

from title_sync import Completion, Session, render_title, socket_identity, summarize


def agent(terminal, status, sequence=1, completion=None):
    return {
        "terminal_id": terminal,
        "agent_status": status,
        "state_change_seq": sequence,
        "completion_seq": completion,
    }


class TitleTests(unittest.TestCase):
    def test_aggregation_uses_distinct_terminals_and_prioritizes_approval(self):
        agents = [agent("a", "working"), agent("a", "working"), agent("b", "working")]
        running, blocked, completed = summarize(agents, {}, 0, False)
        self.assertEqual((running, blocked, completed), (2, 0, {}))
        now = datetime(2026, 12, 4, 20, 42, 6)
        self.assertEqual(
            render_title("studio: gh-terraform", running, blocked, None, now, 0),
            "⠋ studio: gh-terraform · 2 running",
        )
        self.assertEqual(
            render_title("studio: gh-terraform", running, 1, None, now, 1),
            "! studio: gh-terraform · Blocked · 2 running",
        )

    def test_only_current_explicit_completions_count(self):
        agents = [
            agent("boot", "idle"),
            agent("stale", "idle", 3, 2),
            agent("exited", "unknown", 3, 3),
            agent("real", "done", 4, 4),
        ]
        _, _, completed = summarize(agents, {}, 10, False)
        self.assertEqual(completed, {"real": Completion(4, 10, False)})
        _, _, seen = summarize([agent("real", "idle", 4, 4)], completed, 12, True)
        self.assertEqual(seen, completed)
        _, _, next_turn = summarize([agent("real", "idle", 6, 6)], seen, 15, False)
        self.assertEqual(next_turn, {"real": Completion(6, 15, False)})
        _, _, exited = summarize([], next_turn, 16, False)
        self.assertEqual(exited, {})

    def test_completion_uses_local_date_and_marks_initial_observation(self):
        now = datetime(2026, 12, 4, 20, 42, 6)
        completion = Completion(4, now.timestamp(), True)
        self.assertEqual(
            render_title("neo: dotfiles", 0, 0, completion, now, 0),
            "✓ neo: dotfiles · ~20:42:06",
        )
        self.assertEqual(
            render_title("neo: dotfiles", 0, 0, completion, datetime(2026, 12, 5), 0),
            "✓ neo: dotfiles · ~12/04 20:42",
        )

    def test_title_keeps_suffix_when_project_name_is_long(self):
        title = render_title("neo: \x1b" + "a" * 200, 1, 0, None, datetime.now(), 0)
        self.assertEqual(len(title), 200)
        self.assertTrue(title.endswith(" · 1 running"))
        self.assertNotIn("\x1b", title)


class SessionTests(unittest.TestCase):
    def setUp(self):
        directory = self.enterContext(tempfile.TemporaryDirectory(prefix="hts-"))
        self.path = Path(directory) / "zed-test" / "herdr.sock"
        self.path.parent.mkdir()
        self.state_dir = Path(directory)
        self.sock = self.enterContext(socket.socket(socket.AF_UNIX))
        self.sock.bind(str(self.path))
        self.session = Session(self.path, socket_identity(self.path), self.state_dir)
        self.requests = self.enterContext(patch("title_sync.request", side_effect=self.respond))
        self.agents = []
        self.project = "dotfiles"
        self.attached = True

    def respond(self, path, method, result_type, **params):
        self.assertEqual(path, self.path)
        if method == "agent.list":
            return {"agents": self.agents}
        if method == "workspace.list":
            return {"workspaces": [{"focused": True, "label": self.project}]}
        if not self.attached:
            return {"type": result_type, "changed": False, "reason": "no_foreground_client"}
        reason = "cleared" if method == "client.window_title.clear" else "set"
        return {"type": result_type, "changed": True, "reason": reason}

    def tick(self, session=None, frame=0):
        session = session or self.session
        session.refresh("neo")
        session.publish(datetime.now(), frame)

    def test_reconnect_restores_known_completion_and_replaced_socket_drops_it(self):
        self.agents = [agent("a", "working", 3)]
        self.tick()
        self.agents = [agent("a", "done", 4, 4)]
        self.tick()
        saved = self.session.completions["a"]
        self.assertFalse(saved.estimated)

        restarted = Session(self.path, socket_identity(self.path), self.state_dir)
        self.agents = [agent("a", "idle", 4, 4)]
        self.tick(restarted)
        self.assertEqual(restarted.completions["a"], saved)

        self.path.unlink()
        with socket.socket(socket.AF_UNIX) as replacement:
            replacement.bind(str(self.path))
            new_server = Session(self.path, socket_identity(self.path), self.state_dir)
            self.tick(new_server)
        self.assertTrue(new_server.completions["a"].estimated)

    def test_title_updates_on_new_frame_and_clears_on_api_failure(self):
        self.agents = [agent("a", "working")]
        self.tick()
        self.assertEqual(self.requests.call_args.kwargs["title"], "⠋ neo: dotfiles · 1 running")

        self.requests.reset_mock()
        self.session.publish(datetime.now(), 0)
        self.requests.assert_not_called()
        self.session.publish(datetime.now(), 1)
        self.assertEqual(self.requests.call_args.kwargs["title"], "⠙ neo: dotfiles · 1 running")

        def fail_poll(*arguments, **params):
            if arguments[1] == "agent.list":
                raise TimeoutError
            return self.respond(*arguments, **params)

        self.requests.side_effect = fail_poll
        self.tick(frame=2)
        self.assertEqual(self.requests.call_args.args[1], "client.window_title.clear")
        self.assertIsNone(self.session.title)

    def test_workspace_rename_and_agent_exit_are_reflected(self):
        self.agents = [agent("a", "blocked")]
        self.tick()
        self.project = "new project"
        self.tick()
        self.assertEqual(self.requests.call_args.kwargs["title"], "! neo: new project · Blocked")
        self.agents = []
        self.tick()
        self.assertEqual(self.requests.call_args.args[1], "client.window_title.clear")

    def test_unchanged_completion_is_retried_after_client_reattaches(self):
        self.attached = False
        self.agents = [agent("a", "done", 4, 4)]
        self.tick()
        unsent = self.requests.call_args.kwargs["title"]
        self.assertTrue(unsent.startswith("✓"))

        self.requests.reset_mock()
        self.session.publish(datetime.now(), 1)
        self.requests.assert_not_called()

        self.attached = True
        self.tick(frame=2)
        self.assertEqual(self.requests.call_args.kwargs["title"], unsent)
        self.assertEqual(self.session.title, unsent)


if __name__ == "__main__":
    unittest.main()
