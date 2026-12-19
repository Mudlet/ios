---
name: review-own-change
description: >-
  Review a change you have written before a pull request is opened for it: run the review plugin over it, take the
  simplifications, skip the nits, verify the other findings by running them, fix the ones that check out, and repeat.
  Read when a change is ready for a pull request, and again after fixing what a review found.
license: GPL-3.0-or-later
---

# Reviewing your own change

The first version of a fix handles the steps in the issue, and the tests written with it pass. What is still missing
is found in review, and it is better found before the pull request is opened than by a maintainer or a player
afterwards.

When the change is ready for a pull request:

1. Run the [pr-review-toolkit](https://claude.com/marketplace/plugins/pr-review-toolkit) plugin over it: its
   `review-pr` command, told to review the branch's changes (`git diff origin/main...HEAD`), since on its own it
   reviews only what is uncommitted. `.claude/settings.json` enables it for Claude Code on the web, under that
   marketplace's name; elsewhere, install it from Anthropic's official marketplace. Where a session still lacks it,
   run the `code-review` skill at medium or higher in its place, and say so in the pull request.
2. Accept any simplifier suggestions as-is.
3. For the other reviewers, ignore nit findings.
4. Empirically verify the non-nit findings that are left. Reproduce each one by running it, on the merge base and on
   the branch, not by reading the code: the unit tests, the UI tests on the Simulator, or a device for what only a
   device shows ("Commands" in `CLAUDE.md`). Without a Mac, say which findings are left to verify there.
5. Fix those that check out, each with a test that fails without the fix.
6. Do this on a loop until it is good enough. The fixes are a new diff, so they go through the same steps.

Never skip the loop or cut it short to save time, or because a change is small: a fix of one line, a "Build:" fix
and a pull request a subagent wrote go through it too. Merging on Linux checks alone, without waiting for macOS,
leaves it all the more needed.

Then open the pull request with the `open-pr` skill. Its "Other info" names what reviewed the change and how many
rounds ran.
