"""The Apple IDs PolyStore signs with. One is in use: it signs what is installed next and is the one Options shows first.
The others stay for the apps they signed, each renewed with its own (App.account_of), as another team's signature would
make another app of it. PolyStore adds per-account App ID quota caching, pool summaries, and automatic failover
selection (`pick_best`) when installing new apps.

What an Apple ID keeps (its session, team, signing key, certificate list, anisette identities and cached quota) is under
one folder: PolyStore's own for the first one, accounts/<id>/ for each added after it. `state.mine` names a file of the
one at work (`state.account`, "" the first); settings' "account" is the one in use. A task may work with another for an
app; that is only in memory, so however it ends the one in use is as it was."""

import json
import os
import re
import time

from . import state
from .apple import gsa

DIR = "accounts"
QUOTA_FILE = "quota.json"
DEFAULT_FREE_MAX = 10


class Known:
    def __init__(self, ident, account, team):
        self.id, self.account, self.team = ident, account, team        # team: [id, name, "free" or "paid"]

    @property
    def free(self):
        return (self.team[2] if len(self.team) > 2 else "free") != "paid"


def listed():
    """Every Apple ID signed in here, the first one first."""
    out = []
    try:
        names = sorted(n for n in os.listdir(state.path(DIR)) if re.fullmatch("[0-9a-f]{16}", n))
    except OSError:
        names = []
    for ident in [""] + names:
        account = gsa.Account.load(ident)
        team = [x.strip() for x in state.read_text(state.mine("team", ident)).splitlines()]
        if account and team and team[0]:
            out.append(Known(ident, account, team))
    return out


def chosen():
    """The id of the one in use: settings', else the first there is."""
    known, ident = [k.id for k in listed()], state.settings()["account"]
    return ident if ident in known or not known else known[0]


def quota(ident):
    """Cached App ID quota and session health for account `ident`, or None if never checked."""
    raw = state.read_json(state.mine(QUOTA_FILE, ident), keep=False)
    if not isinstance(raw, dict):
        return None
    return raw


def save_quota(ident, *, used=None, max_ids=DEFAULT_FREE_MAX, free=None, next_expiry=None,
               session_ok=None, last_error=None, updated=None):
    """Persist quota/session metadata for `ident`, preserving unspecified fields from the previous record."""
    cur = quota(ident) or {}
    data = dict(cur)
    if used is not None:
        data["used"] = max(0, int(used))
        data["max"] = max(0, int(max_ids))
        data["left"] = max(data["max"] - data["used"], 0)
        data["updated"] = int(time.time() if updated is None else updated)
    elif updated is not None:
        data["updated"] = int(updated)
    if free is not None:
        data["free"] = bool(free)
    if next_expiry is not None:
        data["next_expiry"] = int(next_expiry or 0)
    if session_ok is not None:
        data["session_ok"] = bool(session_ok)
    if last_error is not None:
        data["last_error"] = str(last_error)
    try:
        state.write_private(state.mine(QUOTA_FILE, ident), json.dumps(data))
    except OSError:
        pass
    return data


def record_app_ids(ident, ids, free, max_ids=DEFAULT_FREE_MAX):
    """Update cached quota from a fresh portal App ID list."""
    expiries = [int(a.expires) for a in ids if getattr(a, "expires", 0)]
    return save_quota(ident, used=len(ids), max_ids=max_ids, free=free,
                      next_expiry=min(expiries) if expiries else 0, session_ok=True, last_error="")


def pool_summary(installed=None, used_id=None, known=None):
    """Build enriched account list and aggregate pool stats for the UI snapshot."""
    known = listed() if known is None else known
    used_id = chosen() if used_id is None else used_id
    by_team = {}
    for entry in (installed or ()):
        if getattr(entry, "cert_serial", ""):
            continue
        t = getattr(entry, "team", "")
        if t:
            by_team[t] = by_team.get(t, 0) + 1
    out_accounts = []
    total_used = total_max = total_left = free_accounts = needs_auth = 0
    unlimited = False
    unchecked = 0
    next_expiries = []
    for k in known:
        q = quota(k.id)
        is_free = k.free if (q is None or "free" not in q) else bool(q["free"])
        session_ok = True if q is None else q.get("session_ok", True)
        if not session_ok:
            needs_auth += 1
        if is_free:
            free_accounts += 1
            if q is not None and "used" in q:
                max_n = int(q.get("max", DEFAULT_FREE_MAX))
                used_n = int(q.get("used", 0))
                left_n = max(max_n - used_n, 0)
                total_used += used_n
                total_max += max_n
                total_left += left_n
                if q.get("next_expiry"):
                    next_expiries.append(int(q["next_expiry"]))
            else:
                unchecked += 1
                total_max += DEFAULT_FREE_MAX
        else:
            unlimited = True
        out_accounts.append({
            "id": k.id,
            "email": k.account.email,
            "name": k.account.name(),
            "team": k.team[0],
            "team_name": k.team[1] if len(k.team) > 1 else "",
            "free": is_free,
            "used": k.id == used_id,
            "apps": by_team.get(k.team[0], 0),
            "quota": q,
            "session_ok": session_ok,
        })
    pool = {
        "auto": bool(state.settings().get("pool_auto", True)),
        "count": len(known),
        "free_accounts": free_accounts,
        "unlimited": unlimited,
        "total_used": total_used,
        "total_max": total_max,
        "total_left": total_left,
        "unchecked": unchecked,
        "needs_auth": needs_auth,
        "next_expiry": min(next_expiries) if next_expiries else 0,
    }
    return out_accounts, pool


def pick_best(needed=1, preferred="", exclude=(), known=None):
    """Select the best signed-in Apple ID for a new install.

    Keeps `preferred` when it is healthy and still has enough room (paid, unchecked, or `left >= needed`).
    Otherwise prefers: paid team -> free team with most free App IDs (tie-break: soonest expiry) -> unchecked account.
    Returns None when every account is excluded or known to be full."""
    known = listed() if known is None else known
    ex = set(exclude)
    candidates = [k for k in known if k.id not in ex]
    if not candidates:
        return None

    def info(k):
        q = quota(k.id)
        session_ok = True if q is None else bool(q.get("session_ok", True))
        is_free = k.free if (q is None or "free" not in q) else bool(q["free"])
        has_count = q is not None and "used" in q
        left = None if not is_free else (max(int(q.get("max", DEFAULT_FREE_MAX)) - int(q.get("used", 0)), 0) if has_count else None)
        exp = int(q.get("next_expiry", 0) or 0) if q else 0
        return session_ok, is_free, left, exp

    healthy = [k for k in candidates if info(k)[0]]
    pool = healthy or candidates

    for k in pool:
        if k.id == preferred:
            session_ok, is_free, left, _ = info(k)
            if session_ok and (not is_free or left is None or left >= needed):
                return k.id

    paid = [k for k in pool if not info(k)[1]]
    if paid:
        return paid[0].id

    with_room = []
    unchecked = []
    for k in pool:
        _, _, left, exp = info(k)
        if left is None:
            unchecked.append(k)
        elif left >= needed:
            with_room.append((left, -(exp or 10**12), k))
    if with_room:
        with_room.sort(key=lambda item: (item[0], item[1]), reverse=True)
        return with_room[0][2].id
    if unchecked:
        return unchecked[0].id
    return None


def new(from_):
    """A folder for one more, with the anisette identities and the route of `from_`: Apple took them already, and a new
    identity is often refused (gsa.MISMATCH). The caller signs in into it, or forgets it."""
    ident = os.urandom(8).hex()
    os.makedirs(state.mine("", ident))
    folder = os.path.dirname(state.mine("x", from_))
    for name in os.listdir(folder):
        if name == "anisette-server" or name.startswith("anisette-") and name.endswith(".plist"):
            with open(os.path.join(folder, name), "rb") as f:
                state.write_private(state.mine(name, ident), f)
    return ident


def forget(ident):
    """Its session, team, quota cache and certificate list; of one added later, everything."""
    if ident:
        state.remove_tree(os.path.dirname(state.mine("x", ident)))
        return
    for name in ("account.plist", "certificates.json", "team", QUOTA_FILE):
        try:
            os.remove(state.mine(name, ident))
        except OSError:
            pass
