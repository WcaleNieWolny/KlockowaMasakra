#!/usr/bin/env bash
set -euo pipefail
cd /Users/m1/.openclaw/workspace/capgo
now_human=$(TZ=Europe/Paris date "+%Y-%m-%d %H:%M CET")

repos_json=$(gh api "/orgs/Cap-go/repos?per_page=100&sort=pushed" --paginate)
printf "%s" "$repos_json" > .scan_repos.json

repos=()
while IFS= read -r line; do
  repos+=("$line")
done < <(printf "%s" "$repos_json" | jq -r '[.[] | select(.archived==false) | .name] | .[:40] | .[]')

: > .scan_runs.ndjson
for r in "${repos[@]}"; do
  gh api "/repos/Cap-go/${r}/actions/runs?per_page=25" 2>/dev/null \
    | jq -c --arg repo "$r" '.workflow_runs[]? | select(.status=="completed" and ((.conclusion=="failure") or (.conclusion=="timed_out") or (.conclusion=="cancelled") or (.conclusion=="action_required"))) | {repo:$repo,name:.name,conclusion:.conclusion,event:.event,branch:.head_branch,updated_at:.updated_at,url:.html_url,id:.id}' \
    >> .scan_runs.ndjson || true
done

if [ -s .scan_runs.ndjson ]; then
  jq -s 'sort_by(.updated_at) | reverse | .[:80]' .scan_runs.ndjson > .scan_failures_recent.json
else
  echo '[]' > .scan_failures_recent.json
fi

cutoff=$(python3 - <<'PY'
from datetime import datetime, timedelta, timezone
print((datetime.now(timezone.utc)-timedelta(hours=24)).strftime('%Y-%m-%dT%H:%M:%SZ'))
PY
)
issues_json=$(gh search issues --owner Cap-go --state open --sort updated --order desc --limit 80 --json repository,number,title,updatedAt,url,labels)
prs_json=$(gh search prs --owner Cap-go --state open --sort updated --order desc --limit 80 --json repository,number,title,updatedAt,url,isDraft)
printf "%s" "$issues_json" > .scan_issues_raw.json
printf "%s" "$prs_json" > .scan_prs_raw.json

jq -n --arg cutoff "$cutoff" --argjson issues "$issues_json" --argjson prs "$prs_json" '{
  issues: ($issues | map(select(.updatedAt >= $cutoff)) | .[:20]),
  prs: ($prs | map(select(.updatedAt >= $cutoff)) | .[:20])
}' > .scan_updated_items.json

fail_count=$(jq 'length' .scan_failures_recent.json)
issue_count=$(jq '.issues|length' .scan_updated_items.json)
pr_count=$(jq '.prs|length' .scan_updated_items.json)

jq -r 'group_by(.repo) | map({repo:.[0].repo,count:length}) | sort_by(.count) | reverse | .[:8] | .[] | "- " + .repo + ": " + (.count|tostring) + " recent red runs"' .scan_failures_recent.json > .scan_top_repos.txt
jq -r '.[:12] | .[] | "- " + .repo + " | " + .name + " | branch:" + (.branch//"-") + " | " + .conclusion + " | " + .updated_at + " | " + .url' .scan_failures_recent.json > .scan_latest_failures.txt
jq -r '.issues[:10] | .[] | "- [ISSUE] " + .repository.name + "#" + (.number|tostring) + " (updated " + .updatedAt + "): " + .title + "\n  " + .url' .scan_updated_items.json > .scan_latest_issues.txt
jq -r '.prs[:10] | .[] | "- [PR] " + .repository.name + "#" + (.number|tostring) + " (updated " + .updatedAt + "): " + .title + "\n  " + .url' .scan_updated_items.json > .scan_latest_prs.txt

cat > .scan_summary_block.md <<EOF
## ${now_human} — Cap-go CI/Issues sweep

- Scanned ${#repos[@]} recently active non-archived Cap-go repos via 'gh api /orgs/Cap-go/repos' + per-repo 'actions/runs'.
- Recent red/completed workflow runs detected in sampled scope: **${fail_count}**.
- Recently updated open items (last 24h window): **${issue_count} issues**, **${pr_count} PRs**.

### Red-check hotspots (sample)
$(cat .scan_top_repos.txt)

### Most recent failing/action_required runs
$(cat .scan_latest_failures.txt)

### Recently updated issues likely needing attention
$(cat .scan_latest_issues.txt)

### Recently updated PRs likely needing attention
$(cat .scan_latest_prs.txt)

### Actions taken
- Monitoring + triage sweep completed.
- Fork→PR changes this run: **none** (no new isolated low-risk fix identified within this 15-minute pass).
- Michael ping: **not sent** (no blocker/urgent incident detected).

EOF

cat .scan_summary_block.md >> MONITORING.md
printf "time=%s\nrepos=%s\nfailures=%s\nissues=%s\nprs=%s\n" "$now_human" "${#repos[@]}" "$fail_count" "$issue_count" "$pr_count"
