"""Private ForgeUI accounts and presence. One ASGI worker owns all live connections."""
import argparse
import asyncio
import hashlib
import os
import re
import secrets
import sqlite3
import time
from collections import deque
from contextlib import asynccontextmanager, closing, contextmanager, suppress
from pathlib import Path

from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError
from fastapi import FastAPI, WebSocket, WebSocketDisconnect

ROOT = Path(os.environ.get("FORGE_SOCIAL_DATA", "data"))
DAY = 86400
ADDRESS = re.compile(r"[A-Za-z0-9.-]{1,120}(:[0-9]{1,5})?")
ACTIVITIES = {"Menu", "Editing a deck", "Hosting", "In a lobby", "In a game", "Away"}
@asynccontextmanager
async def lifespan(_app):
    init()
    task = asyncio.create_task(housekeeping())
    try:
        yield
    finally:
        task.cancel()
        with suppress(asyncio.CancelledError):
            await task


app = FastAPI(openapi_url=None, docs_url=None, redoc_url=None, lifespan=lifespan)
hasher = PasswordHasher(time_cost=3, memory_cost=32768, parallelism=1)
dummy = hasher.hash(secrets.token_hex())
clients = {}
auth_slots = asyncio.Semaphore(2)
attempts = deque()


def now():
    return int(time.time())


def digest(token):
    return hashlib.sha256(token.encode()).hexdigest()


@contextmanager
def database():
    ROOT.mkdir(mode=0o700, parents=True, exist_ok=True)
    with closing(sqlite3.connect(ROOT / "social.sqlite3", timeout=3)) as db:
        db.row_factory = sqlite3.Row
        with db:
            yield db


def init():
    with database() as db:
        db.executescript("""
          CREATE TABLE IF NOT EXISTS users(id INTEGER PRIMARY KEY, name TEXT UNIQUE COLLATE NOCASE,
            password TEXT NOT NULL, avatar INTEGER NOT NULL, last_seen INTEGER NOT NULL);
          CREATE TABLE IF NOT EXISTS invites(hash TEXT PRIMARY KEY, expires INTEGER NOT NULL);
          CREATE TABLE IF NOT EXISTS sessions(hash TEXT PRIMARY KEY, uid INTEGER NOT NULL,
            expires INTEGER NOT NULL, remember INTEGER NOT NULL);
          CREATE TABLE IF NOT EXISTS links(sender INTEGER, recipient INTEGER, accepted INTEGER DEFAULT 0,
            PRIMARY KEY(sender, recipient));
          CREATE TABLE IF NOT EXISTS blocks(owner INTEGER, target INTEGER, PRIMARY KEY(owner, target));
        """)
        db.execute("DELETE FROM invites WHERE expires <= ?", (now(),))
        db.execute("DELETE FROM sessions WHERE expires <= ?", (now(),))


def invite():
    code = secrets.token_urlsafe(18)
    with database() as db:
        db.execute("INSERT INTO invites VALUES (?,?)", (digest(code), now() + 7 * DAY))
    return code


def backup():
    folder = ROOT / "backups"
    folder.mkdir(mode=0o700, exist_ok=True)
    path = folder / time.strftime("%Y%m%d.sqlite3", time.gmtime())
    with database() as db, closing(sqlite3.connect(path.with_suffix(".tmp"))) as copy:
        db.backup(copy)
    path.with_suffix(".tmp").replace(path)
    for old in sorted(folder.glob("????????.sqlite3"))[:-7]:
        old.unlink()


async def housekeeping():
    while True:
        await asyncio.sleep(3600)
        try:
            await asyncio.to_thread(backup)
        except (OSError, sqlite3.Error):
            print("Social backup failed", flush=True)


@app.get("/health")
def health():
    return {"ok": True}


def valid_session(db, key):
    row = db.execute("SELECT * FROM sessions WHERE hash=? AND expires>?", (key, now())).fetchone()
    if not row:
        raise PermissionError
    if row["remember"] and row["expires"] < now() + 29 * DAY:
        db.execute("UPDATE sessions SET expires=? WHERE hash=?", (now() + 30 * DAY, key))
    return row["uid"]


async def login(msg):
    op = msg.get("op")
    if op == "resume":
        key = digest(str(msg.get("token", "")))
        with database() as db:
            return valid_session(db, key), key, ""
    if op not in ("register", "login"):
        raise ValueError("Sign in first.")
    while attempts and attempts[0] < now() - 60:
        attempts.popleft()
    if len(attempts) >= 30:
        raise ValueError("Too many attempts. Try again in a minute.")
    attempts.append(now())
    name, password = msg.get("name"), msg.get("password")
    if not isinstance(name, str) or not re.fullmatch(r"[a-zA-Z0-9_]{3,24}", name):
        raise ValueError("Use 3–24 letters, digits or underscores.")
    if not isinstance(password, str) or not 12 <= len(password) <= 128:
        raise ValueError("Use a password with 12–128 characters.")
    code = digest(str(msg.get("invite", "")))
    with database() as db:
        user = db.execute("SELECT * FROM users WHERE name=?", (name,)).fetchone()
        if op == "register" and not db.execute(
                "SELECT 1 FROM invites WHERE hash=? AND expires>?", (code, now())).fetchone():
            raise ValueError("Invalid or expired invitation.")
    async with auth_slots:
        if op == "register":
            hashed = await asyncio.to_thread(hasher.hash, password)
        else:
            try:
                await asyncio.to_thread(hasher.verify, user["password"] if user else dummy, password)
            except VerifyMismatchError:
                raise ValueError("Incorrect name or password.") from None
            if not user:
                raise ValueError("Incorrect name or password.")
    token = secrets.token_urlsafe(32)
    remember = msg.get("remember") is True
    with database() as db:
        if op == "register":
            if not db.execute("DELETE FROM invites WHERE hash=? AND expires>?", (code, now())).rowcount:
                raise ValueError("Invalid or expired invitation.")
            avatar = msg.get("avatar", 0)
            if type(avatar) is not int or not 0 <= avatar < 126:
                raise ValueError("Invalid portrait.")
            try:
                uid = db.execute("INSERT INTO users(name,password,avatar,last_seen) VALUES (?,?,?,?)",
                                 (name, hashed, avatar, now())).lastrowid
            except sqlite3.IntegrityError:
                raise ValueError("That username is taken.") from None
        else:
            uid = user["id"]
        db.execute("DELETE FROM sessions WHERE expires<=?", (now(),))
        db.execute("INSERT INTO sessions VALUES (?,?,?,?)",
                   (digest(token), uid, now() + (30 if remember else 1) * DAY, remember))
    return uid, digest(token), token if remember else ""


def change(db, uid, msg):
    op = msg.get("op")
    if op == "avatar":
        value = msg.get("avatar")
        if type(value) is not int or not 0 <= value < 126:
            raise ValueError("Invalid portrait.")
        db.execute("UPDATE users SET avatar=? WHERE id=?", (value, uid))
        return
    row = db.execute("SELECT id FROM users WHERE name=?", (str(msg.get("target", "")),)).fetchone()
    if not row or row[0] == uid:
        raise ValueError("Player unavailable.")
    other = row[0]
    both = (uid, other, other, uid)
    pair = "(sender=? AND recipient=?) OR (sender=? AND recipient=?)"
    if op == "unblock":
        db.execute("DELETE FROM blocks WHERE owner=? AND target=?", (uid, other))
    elif op in ("block", "remove"):
        db.execute("DELETE FROM links WHERE " + pair, both)
        drop_invites(uid, other)
        drop_invites(other, uid)
        if op == "block":
            db.execute("INSERT OR IGNORE INTO blocks VALUES (?,?)", (uid, other))
    elif op == "accept":
        if not db.execute("UPDATE links SET accepted=1 WHERE recipient=? AND sender=? AND accepted=0",
                          (uid, other)).rowcount:
            raise ValueError("No incoming request.")
    elif op == "add":
        if db.execute("SELECT 1 FROM blocks WHERE (owner=? AND target=?) OR (owner=? AND target=?)",
                      both).fetchone():
            raise ValueError("Player unavailable.")
        if db.execute("SELECT 1 FROM links WHERE " + pair, both).fetchone():
            raise ValueError("Already friends or request pending.")
        db.execute("INSERT INTO links(sender,recipient) VALUES (?,?)", (uid, other))
    else:
        raise ValueError("Unknown request.")


def drop_invites(host, guest):
    for client in clients.values():
        if client["uid"] == host:
            client["invites"].pop(guest, None)


def party(client, uid, db, msg):
    """Invitations live on the host's connection only: never stored, gone when it closes."""
    op, target = msg["op"], str(msg.get("target", ""))
    if op == "uninvite" and not target:
        client["invites"].clear()
        return
    row = db.execute("SELECT id FROM users WHERE name=?", (target,)).fetchone()
    if not row:
        raise ValueError("Player unavailable.")
    other = row[0]
    if op == "uninvite":
        client["invites"].pop(other, None)
    elif op == "decline":
        drop_invites(other, uid)
    else:
        address, lan = msg.get("address"), msg.get("lan", "")
        if not isinstance(address, str) or not ADDRESS.fullmatch(address) or not isinstance(lan, str) \
                or (lan and not ADDRESS.fullmatch(lan)):
            raise ValueError("Invalid party address.")
        if not db.execute("SELECT 1 FROM links WHERE accepted=1 AND "
                          "((sender=? AND recipient=?) OR (sender=? AND recipient=?))",
                          (uid, other, other, uid)).fetchone():
            raise ValueError("Player unavailable.")
        if not any(c["uid"] == other for c in clients.values()):
            raise ValueError("That friend is offline.")
        client["invites"][other] = {"address": address, "lan": lan}


def snapshot(db, uid):
    def profile(who, presence=False):
        user = dict(db.execute("SELECT name,avatar,last_seen FROM users WHERE id=?", (who,)).fetchone())
        if presence:
            user["activity"] = next((c["activity"] for c in clients.values() if c["uid"] == who), "Offline")
            if any(c["uid"] == uid and who in c["invites"] for c in clients.values()):
                user["invited"] = True
            offer = next((c["invites"][uid] for c in clients.values() if c["uid"] == who and uid in c["invites"]), None)
            if offer:
                user["party"] = offer
        else:
            del user["last_seen"]
        return user

    rows = []
    for link in db.execute("SELECT * FROM links WHERE sender=? OR recipient=?", (uid, uid)):
        sent = link["sender"] == uid
        kind = "friend" if link["accepted"] else ("sent" if sent else "incoming")
        rows.append(dict(profile(link["recipient"] if sent else link["sender"], kind == "friend"), kind=kind))
    for row in db.execute("SELECT target FROM blocks WHERE owner=?", (uid,)):
        rows.append(dict(profile(row[0]), kind="blocked"))
    return {"type": "state", "me": profile(uid), "people": rows}


def publish():
    # Coalesce presence changes without letting a slow client stall other accounts.
    with database() as db:
        for client in clients.values():
            state = snapshot(db, client["uid"])
            if client.get("last") != state:
                client["last"] = state
                client["updated"].set()


async def send_states(ws, client):
    while True:
        await client["updated"].wait()
        client["updated"].clear()
        await asyncio.wait_for(ws.send_json(client["last"]), 8)


async def send_terminal(ws, packet):
    # Give clients a chance to consume the last message before the close frame.
    # Godot can discard a buffered message when a proxy delivers both together.
    await ws.send_json(packet)
    with suppress(TimeoutError, WebSocketDisconnect, RuntimeError, OSError):
        await asyncio.wait_for(ws.receive(), 2)


@app.websocket("/ws")
async def socket(ws: WebSocket):
    if ws.headers.get("origin") or len(clients) >= 32:
        await ws.close()
        return
    await ws.accept()
    key = sender = None
    try:
        msg = await asyncio.wait_for(ws.receive_json(), 20)
        if not isinstance(msg, dict):
            raise ValueError("Invalid request.")
        uid, key, token = await login(msg)
        await ws.send_json({"type": "authenticated", "token": token})
        client = {"uid": uid, "activity": "Menu", "invites": {}, "updated": asyncio.Event()}
        clients[ws] = client
        sender = asyncio.create_task(send_states(ws, client))
        publish()
        recent = deque()
        while not sender.done():
            msg = await asyncio.wait_for(ws.receive_json(), 65)
            if not isinstance(msg, dict):
                raise ValueError("Invalid request.")
            while recent and recent[0] < now() - 10:
                recent.popleft()
            if len(recent) >= 40:
                raise ValueError("Please slow down.")
            recent.append(now())
            op = msg.get("op")
            try:
                with database() as db:
                    valid_session(db, key)
                    if op == "logout":
                        db.execute("DELETE FROM sessions WHERE hash=?", (key,))
                    elif op == "presence" and msg.get("activity") in ACTIVITIES:
                        client["activity"] = msg["activity"]
                    elif op in ("invite", "uninvite", "decline"):
                        party(client, uid, db, msg)
                    else:
                        change(db, uid, msg)
                if op == "logout":
                    await send_terminal(ws, {"type": "signed_out"})
                    break
                publish()
            except ValueError as error:
                await ws.send_json({"type": "error", "message": str(error)})
    except PermissionError:
        await send_terminal(ws, {"type": "expired"})
    except (TimeoutError, WebSocketDisconnect, RuntimeError, OSError):
        pass
    except ValueError as error:
        await send_terminal(ws, {"type": "error", "message": str(error) if type(error) is ValueError else "Invalid request."})
    except TypeError:
        await send_terminal(ws, {"type": "error", "message": "Invalid request."})
    finally:
        if sender:
            sender.cancel()
            clients.pop(ws, None)
            with database() as db:
                db.execute("UPDATE users SET last_seen=? WHERE id=?", (now(), uid))
                db.execute("DELETE FROM sessions WHERE hash=? AND remember=0", (key,))
            publish()
        if ws.client_state.name == "CONNECTED":
            await ws.close()


if __name__ == "__main__":
    import uvicorn
    parser = argparse.ArgumentParser()
    parser.add_argument("command", choices=["serve", "invite", "backup"])
    args = parser.parse_args()
    os.umask(0o077)
    init()
    if args.command == "invite":
        print(invite())
    elif args.command == "backup":
        backup()
    else:
        uvicorn.run(app, host=os.getenv("BIND", "127.0.0.1"), port=int(os.getenv("PORT", "8741")),
                    ws_max_size=8192, access_log=False, proxy_headers=False)
