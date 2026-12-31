# Native Tart manager

## User request

Create alternative to TartDesk with a more native UI.
[https://github.com/mohnya-org/TartDesk](https://github.com/mohnya-org/TartDesk)

Use ProjectKit, SwiftDepot, SwiftSkills, swift-settings-ui, swift-forms-ui, etc ... everything that Hancho uses.

## Delegated prompt for PR monitoring

Monitor the open PR for gabriel/tarty on codex/native-tart-manager through completion. Verify checks apply to the latest head. Diagnose and fix any failures on that branch, commit and push necessary fixes, and monitor again after each push. Follow the supplied AGENTS instructions. Do not merge or change repository settings. Report the final checks, head SHA, and any blocker.

## Delegated follow-up for CI

I moved the test preference suites inside the temporary fixtures and appended this message to the prompt log. Please include my changes to Tests/WorkspaceTests.swift and the prompt log in your next CI fix push so the same run covers both. If you already pushed, leave those two files for me. Keep monitoring the latest head as requested.
