# Issue tracker: GitHub issues

Work for this repo is planned in GitHub issues. Use the `gh` CLI (2.94 or later) from inside the clone; it finds the repo itself.

## Shape

- **Spec**: a parent issue for one feature, written as Problem, Solution, User stories, Implementation decisions, Testing decisions, Out of scope.
- **Ticket**: a sub-issue of its spec. One vertical slice that fits one session, with acceptance criteria. Order between tickets uses native "blocked by" links.
- `docs/spec/<skill>.md` is the skill's lasting contract. A feature spec issue closes when its tickets ship; the PR that changes a skill's behaviour also updates its `docs/spec/` file.

## Labels

| Label | Meaning |
|---|---|
| `needs-triage` | New; the maintainer has not judged it yet. Every user issue starts here. |
| `needs-info` | Waiting on the reporter. |
| `ready-for-agent` | Fully specified; an agent can build it unattended. Specs and tickets get it when published. |
| `ready-for-human` | Needs a person: a decision, an account, a manual test on a host. |
| `wontfix` | Will not be done; close as "not planned". |
| `plugin:<skill>` | The plugin it is about. Add one per plugin it touches. |

## Commands

| To | Run |
|---|---|
| Read an issue | `gh issue view <n> --json number,title,body,labels,comments` |
| Publish a spec | `gh issue create --title "Spec: ..." --label ready-for-agent --body-file <file>` |
| Publish a ticket | `gh issue create --parent <spec> --blocked-by <n>,<n> --label ready-for-agent --body-file <file>` (publish blockers first) |
| Link afterwards | `gh issue edit <spec> --add-sub-issue <n>`; `gh issue edit <n> --add-blocked-by <blocker>` |
| Count open blockers | `gh api 'repos/{owner}/{repo}/issues/<n>' --jq .issue_dependencies_summary.blocked_by` (0 means it can start) |
| Claim a ticket | `gh issue edit <n> --add-assignee @me`, before any other write |
| Label | `gh issue edit <n> --add-label <l>` / `--remove-label <l>` |
| Close without a PR | `gh issue comment <n> --body "<what was done>"`, then `gh issue close <n>` |

Find the next ticket of a spec: open, unassigned, no open blocker. The first line wins.

```bash
gh api --paginate 'repos/{owner}/{repo}/issues/<spec>/sub_issues' \
  --jq '.[] | select(.state=="open" and (.assignees|length)==0 and .issue_dependencies_summary.blocked_by==0) | "#\(.number) \(.title)"'
```

## Working a ticket

1. Claim it; done when the issue shows you as assignee.
2. Branch `ai/<slug>`, build it test-first, and check every acceptance criterion.
3. Open a PR whose body has Summary, Evidence (before and after) and Merge danger, and the line `Closes #<n>`; done when CI is green and the PR links the ticket.
4. When the PR merges, GitHub closes the ticket. The spec issue closes once all its tickets are closed.
