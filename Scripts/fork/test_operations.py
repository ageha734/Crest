import os
import unittest
from unittest.mock import patch

import sync
import upstream_pr


class MirrorTests(unittest.TestCase):
    def setUp(self):
        for name in ("tip", "api", "relation", "report"):
            p = patch.object(sync, name)
            setattr(self, name, p.start())
            self.addCleanup(p.stop)

    def test_divergent_mirror_never_writes(self):
        self.tip.side_effect = ["upstream", "local", "integration"]
        self.relation.return_value = "diverged"
        with self.assertRaises(SystemExit):
            sync.sync("apply")
        self.api.assert_not_called()

    def test_fast_forward_and_open_one_integration_pr(self):
        self.tip.side_effect = ["new", "old", "fork", "new", "fork"]
        self.relation.side_effect = ["ahead", "diverged"]
        self.api.side_effect = [{}, [], {"html_url": "sync-pr"}]
        sync.sync("apply")
        self.assertEqual(self.api.call_args_list[0].kwargs["data"], {"sha": "new", "force": False})
        self.assertEqual(self.api.call_args_list[2].kwargs["data"]["head"], "main")
        self.assertEqual(self.api.call_args_list[2].kwargs["data"]["base"], "fork-ci")

    def test_retry_when_main_already_advanced(self):
        self.tip.side_effect = ["new", "new", "old", "new", "old"]
        self.relation.side_effect = ["identical", "diverged", "diverged"]
        self.api.side_effect = [[{"number": 17}], {
            "head": {"repo": {"full_name": sync.FORK}, "ref": "main", "sha": "new"},
            "base": {"ref": "fork-ci"}, "draft": False, "mergeable": True,
            "mergeable_state": "clean", "number": 17, "html_url": "sync-pr"}, {"merged": True}]
        sync.sync("apply")
        self.assertEqual(self.api.call_args_list[-1].kwargs["data"], {"sha": "new", "merge_method": "merge"})


class UpstreamPullTests(unittest.TestCase):
    def setUp(self):
        for name in ("tip", "api", "check_files", "report"):
            p = patch.object(upstream_pr, name)
            setattr(self, name, p.start())
            self.addCleanup(p.stop)
        env = patch.dict(os.environ, {"FORK_PR": "1", "GH_TOKEN": "test-placeholder"})
        env.start()
        self.addCleanup(env.stop)
        self.tip.side_effect = ["feature", "upstream", "feature"]
        self.check_files.return_value = 13

    def pr(self, head):
        return {"head": {"ref": head, "sha": "feature", "repo": {"full_name": sync.FORK}},
                "base": {"ref": "fork-ci"}, "title": "Translate", "body": "Description"}

    def test_both_integration_branches_are_rejected(self):
        for branch in ("main", "fork-ci"):
            with self.subTest(branch=branch):
                self.api.return_value = self.pr(branch)
                with self.assertRaises(SystemExit):
                    upstream_pr.prepare(True)
        self.tip.assert_not_called()

    def test_branch_from_fork_ci_is_rejected(self):
        self.api.side_effect = [self.pr("fix/translation"), {"status": "ahead"}]
        with self.assertRaises(SystemExit):
            upstream_pr.prepare(True)
        self.check_files.assert_not_called()

    def test_preview_does_not_create_a_pr(self):
        self.api.side_effect = [self.pr("fix/translation"), {"status": "diverged"},
                                {"merge_base_commit": {"sha": "base"}}, []]
        upstream_pr.prepare(False)
        self.assertFalse(any(c.kwargs.get("method") == "POST" for c in self.api.call_args_list))

    def test_existing_pr_is_returned(self):
        self.api.side_effect = [self.pr("fix/translation"), {"status": "diverged"},
                                {"merge_base_commit": {"sha": "base"}}, [{"html_url": "existing"}]]
        upstream_pr.prepare(True)
        self.assertFalse(any(c.kwargs.get("method") == "POST" for c in self.api.call_args_list))

    def test_publish_creates_only_an_upstream_draft(self):
        self.api.side_effect = [self.pr("fix/translation"), {"status": "diverged"},
                                {"merge_base_commit": {"sha": "base"}}, [], {"html_url": "new"}]
        upstream_pr.prepare(True)
        result = self.api.call_args_list[-1]
        self.assertEqual(result.args[0], "repos/crest-browser/Crest/pulls")
        self.assertEqual(result.kwargs["data"], {"head": "ageha734:fix/translation", "base": "main",
                                                "draft": True, "title": "Translate", "body": "Description"})
