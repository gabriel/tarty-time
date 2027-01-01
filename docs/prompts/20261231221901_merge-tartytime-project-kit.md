# Merge TartyTime, Tarty and Project Kit

## User request

merge all

## Project Kit PR monitoring

Monitor gabriel/project-kit PR #8 on codex/shared-swift-ci again after merging #9 into it. Check all CI jobs on the latest head, diagnose and fix failures, commit and push any necessary fixes, and recheck every new head. Use /Users/local/projects/project-kit-tarty-release for Git operations, with a temporary worktree for any edits. Preserve existing worktrees. Follow the supplied AGENTS instructions. This prompt is logged in TartyTime. Do not merge, deploy or publish. Report the final SHA and check results.

## Tarty PR monitoring

Monitor gabriel/tarty PR #1 on codex/native-tart-manager again after merging #2 into it. Check all CI jobs on the latest head, diagnose and fix failures, commit and push any necessary fixes, and recheck every new head. In /Users/local/projects/Tarty this repository is the tarty-original remote. Use a separate temporary worktree for any edits and preserve the TartyTime checkout. Follow the supplied AGENTS instructions. This prompt is logged in TartyTime. Do not merge, deploy or publish. Report the final SHA and check results.

## TartyTime PR monitoring

Monitor gabriel/tarty-time PR #2 on codex/verify-tartytime-download again after including the installation and merge prompt logs. Check all CI jobs on the latest head, diagnose and fix failures, commit and push any necessary fixes, and recheck every new head. Use /Users/local/projects/Tarty and the origin remote. Follow the supplied AGENTS instructions. This prompt is already logged. Do not merge, deploy or publish. Report the final SHA and check results.
