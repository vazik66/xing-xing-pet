"""Offline checks for screen requests and the native Codex coordinator."""

import json
import threading
import unittest
from datetime import datetime, timedelta
from unittest.mock import MagicMock, patch

import agents
import brain
import screen


class CompanionTests(unittest.TestCase):
    def test_explicit_capture(self):
        for text in (
            "Что на экране?",
            "Глянь, что у меня на экране",
            "What's on my screen?",
            "Look at the screen",
        ):
            self.assertTrue(screen.requested(text))
        for text in ("Не смотри на экран", "How do I take a screenshot?", "Look at the screenplay"):
            self.assertFalse(screen.requested(text))

    def test_writes_require_current_intent(self):
        for text in (
            "Show the last agent message",
            "What did they do?",
            "Не отправляй, только прочти",
            "Скажи, что делает агент",
        ):
            self.assertEqual({t["name"] for t in agents.tools(text)}, {"list_agents", "read_agent"})
        self.assertFalse(agents.requested("How do I create an agent?", False))
        self.assertFalse(agents.requested("Что они сделали?", False))
        self.assertTrue(agents.requested("Что они сделали?", True))

    def test_paged_local_dates_and_stable_numbers(self):
        now = datetime.now()
        rows = [
            dict(id=str(n), updatedAt=(now - timedelta(days=n)).timestamp(), name="Garden")
            for n in range(3)
        ]
        rpc = MagicMock()
        rpc.call.side_effect = [dict(data=rows[:1], nextCursor="next"), dict(data=rows[1:])]
        book = agents.Directory()
        self.assertEqual(book.search(rpc, "garden", "both"), [1, 2])
        self.assertEqual(book.remember(rows[1]), 2)
        self.assertEqual(book.rows[2]["id"], "1")

    def test_tool_routing_and_followup(self):
        b = brain.Brain()
        b.binary = "fixture"
        cancel = threading.Event()
        agent = dict(id="saved", updatedAt=1, name="Garden")
        rpc = MagicMock()
        worker = MagicMock()
        rpc.call.return_value = dict(thread=dict(id="router"))
        item = dict(type="agentMessage", text="Finished")
        worker.call.side_effect = [
            dict(data=[agent]),
            dict(thread=dict(turns=[dict(items=[item])])),
            dict(thread=agent),
        ]
        worker.submit.return_value = "Received"

        def run(thread, text):
            current = json.loads(text)["current"]

            def invoke(name, **args):
                return rpc.tool(dict(threadId=thread, tool=name, arguments=args))

            with self.assertRaises(ValueError):
                rpc.tool(dict(threadId="other", tool="list_agents", arguments={}))
            if current.startswith("List"):
                self.assertIn(
                    "Garden", invoke("list_agents", query="", period="any", archived=False)
                )
                with self.assertRaises(ValueError):
                    invoke("create_agent", message="Unexpected")
            elif current.startswith("What"):
                self.assertEqual(json.loads(text)["recent"][0]["id"], 1)
                self.assertIn("Finished", invoke("read_agent", id=1))
            else:
                with self.assertRaises(ValueError):
                    invoke("send_agent", id=99, message="Wrong target")
                self.assertIn("Received", invoke("send_agent", id=1, message="Summarize"))
                with self.assertRaises(ValueError):
                    invoke("send_agent", id=1, message="Duplicate")
            return "OK"

        rpc.submit.side_effect = run
        with patch.object(brain, "Server") as server:
            server.return_value.__enter__.side_effect = [rpc, worker, rpc, worker, rpc, worker]
            for text in ["List agents", "What did they do?", "Ask them to summarize"]:
                self.assertEqual(b.answer(text, [], [], True, cancel, lambda _: None)[0], "OK")
        worker.submit.assert_called_once_with("saved", "Summarize")

    def test_new_agent_is_resumable(self):
        b = brain.Brain()
        b.binary = "fixture"
        with patch.object(brain, "Server") as server:
            rpc = server.return_value.__enter__.return_value
            rpc.call.return_value = dict(thread=dict(id="saved", updatedAt=1))
            rpc.submit.return_value = "OK"
            b.agent_command("/new Check the plan", threading.Event())
            self.assertEqual(rpc.call.call_args.args[1]["sandbox"], "read-only")
            self.assertFalse(rpc.call.call_args.args[1]["ephemeral"])
            self.assertEqual(b.directory.recent, [1])
            rpc.submit.assert_called_once_with("saved", "Check the plan")


if __name__ == "__main__":
    unittest.main()
