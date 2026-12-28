"""Source-only contract for the GitHub Actions release admission condition.

This tests the closed expression and a truth-table model of its GitHub event
semantics; it does not run a build, dispatch a workflow or attempt publication.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = ROOT / '.github/workflows/web-runner-release.yml'
CONDITION = ("github.ref == 'refs/heads/main' && "
             "(github.event_name == 'workflow_dispatch' || "
             "(github.event_name == 'push' && "
             "!contains(github.event.head_commit.message, '[cafe-code-only]')))")


def eligible(ref, event, message):
    # GitHub's contains() string comparison is case-insensitive.
    return ref == 'refs/heads/main' and (
        event == 'workflow_dispatch' or
        (event == 'push' and '[cafe-code-only]' not in message.casefold())
    )


class RunnerReleaseGuardTest(unittest.TestCase):
    def test_exact_closed_workflow_condition(self):
        source = WORKFLOW.read_text(encoding='utf-8')
        self.assertEqual(source.count('    if: ' + CONDITION + '\n'), 1)
        self.assertIn('  workflow_dispatch:\n', source)
        self.assertIn('    branches: [main]\n', source)
        self.assertIn("      - 'web-runner/**'\n", source)
        self.assertNotIn("      - '.github/workflows/web-runner-release.yml'\n", source)
        # Preserve the immutable release collision refusal; the job condition
        # does not authorize replacement or reduce existing byte verification.
        self.assertIn('refusing to replace $tag.', source)
        self.assertIn('refusing to mutate it.', source)
        self.assertIn('gh release create $tag', source)

    def test_future_candidate_cannot_use_legacy_publisher(self):
        source = WORKFLOW.read_text(encoding='utf-8')
        self.assertEqual(source.count("if ([version]$version -ge [version]'0.7.18')"), 1)
        self.assertLess(source.index("if ([version]$version -ge [version]'0.7.18')"),
                        source.index("./web-runner/Build-WebRunner.ps1"))
        review = (ROOT / '.github/workflows/web-runner-build-only-review.yml').read_text(encoding='utf-8')
        self.assertIn("  workflow_dispatch:", review)
        self.assertNotIn("  push:", review)
        self.assertNotIn("  pull_request:", review)
        self.assertNotIn("contents: write", review)
        self.assertNotIn("gh release create", review)
        self.assertNotIn("environment:", review)
        self.assertIn("github.run_attempt == 1", review)
        self.assertIn("github.actor == 'fabjoncela' && github.triggering_actor == 'fabjoncela'", review)
        self.assertIn("$env:EXPECTED_SOURCE -cne $env:GITHUB_SHA", review)
        self.assertIn("--signer-digest $env:GITHUB_SHA", review)
        self.assertIn("--source-digest $env:GITHUB_SHA", review)
        self.assertIn("cafe-web-runner-0.7.18-review-not-for-install", review)

    def test_event_matrix(self):
        main = 'refs/heads/main'
        cases = [
            (main, 'push', 'Review code [cafe-code-only]', False),
            (main, 'push', 'Review code [CAFE-CODE-ONLY]', False),
            (main, 'push', 'Release Runner 0.7.18', True),
            (main, 'workflow_dispatch', '', True),
            ('refs/heads/review/runner', 'push', 'Release Runner 0.7.18', False),
            ('refs/heads/review/runner', 'workflow_dispatch', '', False),
            (main, 'pull_request', '', False),
        ]
        for ref, event, message, expected in cases:
            with self.subTest(ref=ref, event=event, message=message):
                self.assertEqual(eligible(ref, event, message), expected)


if __name__ == '__main__':
    unittest.main()
