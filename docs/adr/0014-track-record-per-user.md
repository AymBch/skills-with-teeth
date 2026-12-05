# 0014: One Track record per user, not per repo

2026-12-05. Status: accepted.

Tools usually keep project data inside the project. A per-repo Track record would start empty in every new repo, and Human jobs such as building a house have no repo at all. We decided to keep one Track record per user under `~/.local/state/honest-estimates/`, with a project field on each entry, so agent speed learned in one project helps the next. We rejected a per-repo file and a mix of both. The cost is that the record is not shared with a team through git, and moving it later means a migration of every user's data.
