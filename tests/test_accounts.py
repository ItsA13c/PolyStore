"""More than one Apple ID (accounts.py): each app is renewed with the one that signed it, a sign-in that fails leaves
everything as it was, and signing out of one leaves the others.

    python3 -I tests/test_accounts.py"""

import os
import sys
import time
import unittest
from unittest.mock import patch

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import helpers  # noqa: E402,F401
from baristore import accounts, app as app_mod, doctor, install, state  # noqa: E402
from baristore.apple import gsa, portal  # noqa: E402

ONE, TWO = "one@example.com", "two@example.com"


class Accounts(unittest.TestCase):
    def setUp(self):
        self.app = app_mod.App()
        self.app.online = lambda need=False: None
        self.app.step = lambda text: None
        self.addCleanup(self.clean)
        self.teams = {ONE: "TEAM1", TWO: "TEAM2"}
        for p in (patch.object(gsa, "login", side_effect=self.apple), patch.object(portal, "Portal", self.portal)):
            p.start()
            self.addCleanup(p.stop)

    def clean(self):
        for k in accounts.listed():
            accounts.forget(k.id)
        state.remove_tree(state.path(accounts.DIR))
        state.account = ""
        state.save_settings({"account": ""})
        install.save_installed([])

    def apple(self, email, password, ask, status):
        if password == "wrong":
            raise gsa.LoginError("no")
        return type("Gs", (), {"route": ("https://a.example", None)})(), gsa.Account(email=email, adsid="1")

    def portal(self, gs, account, tv=False):
        team = portal.Team(self.teams[account.email], account.email[:3], "free", True)
        return type("P", (), {"teams": lambda self: [team]})()

    def both(self):
        with patch.object(gsa, "_save_route"):
            self.app.login(ONE, "right")
            self.app.add_account(TWO, "right")
        first, second = accounts.listed()
        return first.id, second.id

    def test_added_and_in_use(self):
        first, second = self.both()
        self.assertEqual((first, state.account, accounts.chosen()), ("", second, second))
        s = self.app.snapshot()
        self.assertEqual([(k["email"], k["team"], k["used"]) for k in s["accounts"]],
                         [(ONE, "TEAM1", False), (TWO, "TEAM2", True)])
        self.assertEqual((s["setup"]["email"], s["setup"]["team"]), (TWO, "TEAM2"))
        self.app.use_account(first)
        self.assertEqual(self.app.snapshot()["setup"]["email"], ONE)
        self.assertEqual(app_mod.App().snapshot()["setup"]["email"], ONE, "kept over a start")
        with self.assertRaises(app_mod.TaskError):
            self.app.use_account("0" * 16)
        with patch.object(gsa, "_save_route"):
            self.app.add_account(TWO, "right")
        self.assertEqual(len(accounts.listed()), 2, "one that is here is signed in again")
        self.assertEqual(accounts.chosen(), second)

    def test_a_sign_in_that_fails_changes_nothing(self):
        with patch.object(gsa, "_save_route"):
            self.app.login(ONE, "right")
        with self.assertRaises(gsa.LoginError):
            self.app.add_account(TWO, "wrong")
        self.assertEqual([k.account.email for k in accounts.listed()], [ONE])
        self.assertEqual(os.listdir(state.path(accounts.DIR)), [])
        self.assertEqual((state.account, self.app.snapshot()["setup"]["email"]), ("", ONE))

    def test_each_app_with_its_own(self):
        first, second = self.both()
        install.save_installed([install.Installed(bundle_id=b, name=b, team=t, expires=int(time.time()) + 9)
                                for b, t in (("a", "TEAM1"), ("b", "TEAM2"), ("c", "GONE"))])
        a, b, c = install.installed()
        self.assertEqual([self.app.account_of(e) for e in (a, b, c)], [first, second, second])
        worked = []

        def job(signer=""):
            worked.append(state.account)
            return app_mod.Job(None, None, None, "udid", "iPhone")
        self.app.job = job
        self.app.refresh_apple = lambda job, entries, report: worked.append([e.name for e in entries])
        self.app.finish = lambda job: ""
        task = self.run_task(lambda x: x.refresh_all())
        self.assertEqual(worked, [first, ["a"], second, ["b", "c"]], task)
        self.assertEqual((state.account, self.app.snapshot()["setup"]["email"]), (second, TWO), "the one in use again")
        worked.clear()
        of, made = self.app.jobs()
        self.assertIs(of(a), of(a))
        self.assertIsNot(of(a), of(b))
        self.assertEqual((worked, len(made)), ([first, second], 2))

    def run_task(self, job):
        self.assertTrue(self.app.spawn("Refreshing all apps", None, job))
        with self.app.busy_lock:        # let go once the task ended
            return self.app.snapshot()["task"]

    def test_signed_out_of_one(self):
        first, second = self.both()
        folder = os.path.dirname(state.mine("x", second))
        self.assertTrue(os.path.isdir(folder))
        self.app.sign_out(second)
        self.assertFalse(os.path.exists(folder))
        s = self.app.snapshot()
        self.assertEqual((s["setup"]["email"], [k["email"] for k in s["accounts"]]), (ONE, [ONE]))
        with patch.object(gsa, "_save_route"):
            self.app.add_account(TWO, "right")
        self.app.sign_out("")
        self.assertEqual(self.app.snapshot()["setup"]["email"], TWO, "the one added after the first stays")
        self.app.sign_out()
        s = self.app.snapshot()
        self.assertEqual((s["setup"]["signed_in"], s["accounts"]), (False, []))

    def test_none_of_them_is_in_the_log(self):
        self.both()
        text = doctor.public(self.app, "%s and %s of TEAM1 and TEAM2" % (ONE, TWO))
        for word in (ONE, TWO, "TEAM1", "TEAM2"):
            self.assertNotIn(word, text)

    def test_pool_summary_and_pick_best(self):
        first, second = self.both()
        # Preferred account with unknown quota stays chosen.
        self.assertEqual(accounts.pick_best(preferred=first), first)
        # First is full (10/10), second has 6 free -> failover to second.
        accounts.save_quota(first, used=10, max_ids=10, free=True, session_ok=True)
        accounts.save_quota(second, used=4, max_ids=10, free=True, session_ok=True)
        self.assertEqual(accounts.pick_best(preferred=first), second)
        # Second has expired session -> don't choose it over a healthy one with room.
        accounts.save_quota(first, used=9, max_ids=10, free=True, session_ok=True)
        accounts.save_quota(second, used=0, max_ids=10, free=True, session_ok=False)
        self.assertEqual(accounts.pick_best(preferred=second), first)
        # Both full -> None.
        accounts.save_quota(first, used=10, max_ids=10, free=True, session_ok=True)
        accounts.save_quota(second, used=10, max_ids=10, free=True, session_ok=True)
        self.assertIsNone(accounts.pick_best(preferred=first))
        # Summary aggregates accurately.
        install.save_installed([install.Installed(bundle_id="app.one", name="One", team="TEAM1", expires=int(time.time()) + 9)])
        accts, summary = accounts.pool_summary(installed=install.installed(), used_id=first)
        self.assertEqual(summary["count"], 2)
        self.assertEqual(summary["total_used"], 20)
        self.assertEqual(summary["total_max"], 20)
        self.assertEqual(summary["total_left"], 0)
        self.assertEqual(summary["needs_auth"], 0)
        by_id = {a["id"]: a for a in accts}
        self.assertEqual(by_id[first]["apps"], 1)
        self.assertEqual(by_id[second]["apps"], 0)

    def test_pool_job_failover_and_team_affinity(self):
        first, second = self.both()
        self.app.use_account(first)
        accounts.save_quota(first, used=10, max_ids=10, free=True, session_ok=True)
        accounts.save_quota(second, used=2, max_ids=10, free=True, session_ok=True)
        picked_for = []

        def fake_job(signer=""):
            picked_for.append(state.account)
            team_id = "TEAM1" if state.account == first else "TEAM2"
            return app_mod.Job(None, None, portal.Team(team_id, team_id, "free", True), "udid", "iPhone")

        self.app.job = fake_job
        # New install automatically fails over from full `first` to `second`.
        new_entry = install.Installed(original_id="com.example.new", name="New")
        job = self.app.pool_job("", new_entry, install.Reuse())
        self.assertEqual(job.team.id, "TEAM2")
        self.assertEqual(picked_for, [second])
        # Replacing an existing app keeps its original team (`TEAM1`), never migrates teams.
        picked_for.clear()
        existing = install.Installed(bundle_id="com.example.old.TEAM1", original_id="com.example.old",
                                     name="Old", team="TEAM1")
        job2 = self.app.pool_job("", existing, install.Reuse(pick=existing.bundle_id))
        self.assertEqual(job2.team.id, "TEAM1")
        self.assertEqual(picked_for, [first])

    def test_refresh_isolates_expired_account(self):
        first, second = self.both()
        install.save_installed([
            install.Installed(bundle_id="app.a", name="A", team="TEAM1", expires=int(time.time()) + 9),
            install.Installed(bundle_id="app.b", name="B", team="TEAM2", expires=int(time.time()) + 9),
        ])
        refreshed = []

        def job(signer=""):
            if state.account == first:
                raise gsa.SessionEnded("expired")
            return app_mod.Job(None, None, portal.Team("TEAM2", "two", "free", True), "udid", "iPhone")

        self.app.job = job
        self.app.refresh_apple = lambda job, entries, report: [
            (refreshed.append(e.name), report.done(e)) for e in entries
        ]
        self.app.finish = lambda job: ""
        with self.assertRaises(app_mod.Summary):
            self.app.refresh_all()
        self.assertEqual(refreshed, ["B"], "healthy account must still refresh")
        self.assertFalse(accounts.quota(first)["session_ok"])
        self.assertTrue(accounts.quota(second)["session_ok"])

    def test_import_from_baristore_non_destructive(self):
        import json
        import tempfile
        with tempfile.TemporaryDirectory() as src, tempfile.TemporaryDirectory() as dst:
            os.makedirs(os.path.join(src, "accounts", "0123456789abcdef"))
            with open(os.path.join(src, "installed.json"), "w") as f:
                f.write('[{"bundle_id":"com.test.app","team":"TEAM1"}]')
            with open(os.path.join(src, "settings.json"), "w") as f:
                f.write('{"theme":"light","oled":false,"language":"es"}')
            with open(os.path.join(src, "accounts", "0123456789abcdef", "team"), "w") as f:
                f.write("TEAM2\ntwo\nfree\n")
            with patch.dict(os.environ, {"BARISTORE_HOME": src, "POLYSTORE_HOME": dst}):
                res = state.import_from_baristore()
            self.assertFalse(res["same"])
            self.assertGreaterEqual(res["copied"], 3)
            self.assertTrue(os.path.isfile(os.path.join(src, "installed.json")), "source untouched")
            self.assertTrue(os.path.isfile(os.path.join(dst, "installed.json")))
            self.assertTrue(os.path.isfile(os.path.join(dst, "accounts", "0123456789abcdef", "team")))
            with open(os.path.join(dst, "settings.json")) as f:
                s = json.load(f)
            self.assertEqual((s["theme"], s["oled"], s["pool_auto"], s["language"]), ("dark", True, True, "es"))


if __name__ == "__main__":
    unittest.main(verbosity=1)
