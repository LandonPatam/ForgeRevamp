# ForgeUI social service

This optional service powers the **Friends** terminal on the home screen. It runs independently of Forge,
the lobby and the Save Disk files. Players can build decks, play and connect manually
with the social service offline.

## Start on the Ubuntu host

The host needs Docker Compose and Tailscale. Run these commands from this directory.

```sh
sudo docker compose up -d --build
sudo docker compose ps
curl -fsS http://127.0.0.1:8741/health
tailscale serve status
```

The container publishes port 8741 on loopback only. On a machine with no existing
Serve configuration at the HTTPS root, run the following command.

```sh
sudo tailscale serve --bg http://127.0.0.1:8741
```

Follow any administrator approval prompt. Use private Serve. Enabling HTTPS lists
the machine and tailnet DNS names in public certificate records. Leave Funnel off.
Give the other players access to the server in Tailscale and share the full
`machine.network.ts.net` hostname printed by Serve. From a connected device
visit `https://machine.network.ts.net/health` and check for `{"ok":true}`.
The local health check alone cannot establish that other devices have access.

## Invite a player

Run this once per player, including the host.

```sh
sudo docker compose exec -T social python server.py invite
```

Send each code privately. Codes expire in seven days and can be used once.
In the updated game open **Sign in** on the Friends terminal, then **Create account**. Enter the
hostname, a unique 3–24 character username (letters, digits, underscores),
a separate 12–128 character password and the invitation code. Keep Remember me
checked on personal devices. Add friends by username. Only accepted friends can
see activity and last seen. Use the game avatar button to copy a preset portrait.

Remember me stores a bearer session in `user://social.cfg` on the player’s device.
Keep the file private. Sessions expire after approximately 30 inactive days and
renew during use. Signing out while connected revokes this device's session.
Forgetting a login offline only removes its local copy. Unchecked logins end
on disconnect. The service stores Argon2id password hashes, hashed invitation
and session tokens, account profiles, friendships, blocks and last-seen times.
It receives no hand, deck or game information beyond a short activity label.

## Party invitations

**Invite** on an online friend's row (home Friends list or Manage friends) opens a lobby if
needed and offers that friend a seat. **Join** on their side connects with their selected deck.
The host's public and same-network addresses pass through the service to that friend only.
They are held in memory on the host's connection, never stored, and dropped when the friend
joins or declines, the lobby closes, the match starts or the host disconnects. The service does
not relay the game: the host's port must still be reachable (see `docs/online-play.md`).
Update the server before the game builds; an older server answers that it needs an update.

## Operations

Use one server process. Live sockets are tracked in memory. A Docker named volume
holds the SQLite database. Keep the same Compose project name across updates.
The service takes a SQLite backup hourly into a UTC-dated file and retains seven
dates in that same volume. This command takes one immediately.

```sh
sudo docker compose exec -T social python server.py backup
```

Keep separate private copies for disk failure. Rebuild using the startup command.
Do not remove the volume when updating. There is no account reset UI, match
relay or synchronization of saves in this version.

## Local checks

With Python 3.13, install the requirements and httpx for the test client.
Run `python social/test_server.py` and `python social/test_godot.py` from the
ForgeUI repository root. Set FORGE_GODOT_PATH if needed. Tests create disposable
databases and use local sockets. Production clients use validated WSS to the
configured Tailscale hostname.
