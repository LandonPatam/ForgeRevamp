import tempfile
import unittest
from pathlib import Path
from fastapi.testclient import TestClient
import server


class SocialTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        old = server.ROOT
        self.addCleanup(setattr, server, "ROOT", old)
        server.ROOT = Path(folder.name)
        server.init()
        server.attempts.clear()

    def test_presence(self):
        code = server.invite()
        credentials = dict(op="register", name="Host", password="a test password", invite=code, remember=True)
        with TestClient(server.app) as app, app.websocket_connect("/ws") as a:
            a.send_json(credentials)
            token = a.receive_json()["token"]
            self.assertTrue(token)
            self.assertEqual(a.receive_json()["people"], [])
            with app.websocket_connect("/ws") as denied:
                denied.send_json(dict(credentials, name="Other"))
                self.assertEqual(denied.receive_json()["type"], "error")
            with app.websocket_connect("/ws") as b:
                b.send_json(dict(credentials, name="Other", invite=server.invite(), remember=False))
                self.assertEqual(b.receive_json()["token"], "")
                b.receive_json()
                a.send_json(dict(op="add", target="OTHER"))
                self.assertEqual(a.receive_json()["people"][0]["kind"], "sent")
                incoming = b.receive_json()["people"][0]
                self.assertNotIn("activity", incoming)
                self.assertNotIn("last_seen", incoming)
                b.send_json(dict(op="accept", target="Host"))
                self.assertEqual(a.receive_json()["people"][0]["activity"], "Menu")
                b.receive_json()
                b.send_json(dict(op="presence", activity="In a game"))
                self.assertEqual(a.receive_json()["people"][0]["activity"], "In a game")
            self.assertEqual(a.receive_json()["people"][0]["activity"], "Offline")
        server.backup()
        self.assertEqual(len(list((server.ROOT / "backups").glob("*.sqlite3"))), 1)
        with TestClient(server.app) as app, app.websocket_connect("/ws") as a:
            a.send_json(dict(op="resume", token=token))
            self.assertEqual(a.receive_json()["type"], "authenticated")
            self.assertEqual(a.receive_json()["people"][0]["name"], "Other")
            with app.websocket_connect("/ws") as b:
                b.send_json(dict(op="login", name="other", password="a test password"))
                self.assertEqual(b.receive_json()["type"], "authenticated")
                b.receive_json()
                a.receive_json()
                a.send_json(dict(op="block", target="Other"))
                self.assertEqual(a.receive_json()["people"][0]["kind"], "blocked")
                self.assertFalse(b.receive_json()["people"])
                b.send_json(dict(op="add", target="Host"))
                self.assertEqual(b.receive_json()["type"], "error")
            a.send_json(dict(op="logout"))
            self.assertEqual(a.receive_json()["type"], "signed_out")
            with app.websocket_connect("/ws") as denied:
                denied.send_json(dict(op="resume", token=token))
                self.assertEqual(denied.receive_json()["type"], "expired")

    def test_party_invites(self):
        def join(ws, name):
            ws.send_json(dict(op="register", name=name, password="a test password", invite=server.invite()))
            ws.receive_json()
            ws.receive_json()

        offer = dict(op="invite", target="Guest", address="203.0.113.5", lan="192.168.1.4:36743")
        with TestClient(server.app) as app, app.websocket_connect("/ws") as guest:
            join(guest, "Guest")
            with app.websocket_connect("/ws") as host:
                join(host, "Host")
                host.send_json(offer)  # Strangers cannot invite.
                self.assertEqual(host.receive_json()["message"], "Player unavailable.")
                host.send_json(dict(op="add", target="Guest"))
                host.receive_json()
                guest.receive_json()
                host.send_json(offer)  # Neither can an unanswered request.
                self.assertEqual(host.receive_json()["type"], "error")
                guest.send_json(dict(op="accept", target="Host"))
                host.receive_json()
                guest.receive_json()
                for bad in ["", "a b", "http://x/", "x" * 200, None, 5]:
                    host.send_json(dict(offer, address=bad))
                    self.assertEqual(host.receive_json()["message"], "Invalid party address.")
                host.send_json(offer)
                self.assertTrue(host.receive_json()["people"][0]["invited"])
                seen = guest.receive_json()["people"][0]
                self.assertEqual(seen["party"], {"address": "203.0.113.5", "lan": "192.168.1.4:36743"})
                guest.send_json(dict(op="decline", target="Host"))
                self.assertNotIn("invited", host.receive_json()["people"][0])
                self.assertNotIn("party", guest.receive_json()["people"][0])
                host.send_json(offer)
                host.receive_json()
                self.assertIn("party", guest.receive_json()["people"][0])
                host.send_json(dict(op="uninvite"))
                host.receive_json()
                self.assertNotIn("party", guest.receive_json()["people"][0])
                host.send_json(offer)
                host.receive_json()
                self.assertIn("party", guest.receive_json()["people"][0])
            # The host's connection closing withdraws its invitations.
            self.assertNotIn("party", guest.receive_json()["people"][0])

    def test_renewal(self):
        with server.database() as db:
            db.execute("INSERT INTO sessions VALUES ('hash',1,?,1)", (server.now()+1,))
            self.assertEqual(server.valid_session(db, "hash"), 1)
            self.assertGreater(db.execute("SELECT expires FROM sessions").fetchone()[0], server.now()+29*server.DAY)
            db.execute("UPDATE sessions SET expires=0")
            with self.assertRaises(PermissionError):
                server.valid_session(db, "hash")


if __name__ == "__main__":
    unittest.main()
