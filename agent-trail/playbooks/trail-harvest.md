# Trail harvest
**Read when:** the user asks for a harvest or session insights worth adding to the agent trail.

Report first; write only proposals the user approves in this session. If you picked this playbook yourself, ask before starting. Never commit.

1. Review the whole session since the last harvest: repeated reads, searches outside the repository, wrong turns, failed commands and corrections, stale trail statements, and notes or drafts outside the trail.
2. Keep durable invariants, traps, commands, routes and reasons useful to an agent starting similar work; omit case-specific details.
3. Re-check verified parts against the code. Mark unverified parts `Unverified:` and say what would verify them.
4. Check the existing trail; correct an existing statement before proposing a new one and do not propose duplicates.
5. Report `Trail harvest: none — <why>` or one line per proposal (`<file>: <statement> — evidence: <path:line or command>`); ask which to add.
6. Write only approved proposals and run the checker from the repository root: `powershell -NoProfile -File .\agent-trail\tools\check_agent_trail.ps1`.
