#!/usr/bin/env node
import { execFileSync } from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'

const ORG = process.env.CAPGO_ORG || 'Cap-go'
const OUT_DIR = process.env.CAPGO_OUT_DIR || '/Users/m1/.openclaw/workspace/capgo'
const NOW = new Date().toISOString()

function ghJson(args, { retries = 3 } = {}) {
  let lastErr
  for (let i = 1; i <= retries; i++) {
    try {
      const out = execFileSync('gh', args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] })
      return JSON.parse(out)
    } catch (err) {
      lastErr = err
      if (i < retries) {
        const ms = 500 * i
        Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms)
      }
    }
  }
  throw lastErr
}

function ghText(args) {
  return execFileSync('gh', args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] })
}

function getRepos(org) {
  return ghJson(['api', '--paginate', `orgs/${org}/repos?per_page=100&type=all`])
}

function getOpenIssues(fullName) {
  return ghJson(['api', '--paginate', `repos/${fullName}/issues?state=open&per_page=100`])
}

function toMd(summary) {
  const lines = []
  lines.push(`# Cap-go open issues report`)
  lines.push('')
  lines.push(`Generated: ${summary.generatedAt}`)
  lines.push(`Organization: ${summary.org}`)
  lines.push(`Repos scanned: ${summary.repoCount}`)
  lines.push(`Repos with open issues: ${summary.reposWithOpenIssues}`)
  lines.push(`Open issues (excluding PRs): ${summary.openIssueCount}`)
  lines.push('')

  for (const r of summary.byRepo) {
    lines.push(`## ${r.repo} (${r.count})`)
    for (const it of r.issues) {
      lines.push(`- [#${it.number}](${it.url}) ${it.title} _(updated ${it.updated_at}, by @${it.author})_`)
    }
    lines.push('')
  }
  return lines.join('\n')
}

function main() {
  fs.mkdirSync(OUT_DIR, { recursive: true })

  // quick auth sanity check
  ghText(['auth', 'status'])

  const repos = getRepos(ORG)
    .filter(r => r && r.full_name && r.has_issues)
    .sort((a, b) => a.full_name.localeCompare(b.full_name))

  const allIssues = []
  const errors = []

  for (const repo of repos) {
    try {
      const items = getOpenIssues(repo.full_name)
      for (const it of items) {
        if (it.pull_request) continue
        allIssues.push({
          repo: repo.full_name,
          number: it.number,
          title: it.title,
          url: it.html_url,
          created_at: it.created_at,
          updated_at: it.updated_at,
          author: it.user?.login || 'unknown',
          labels: (it.labels || []).map(l => l.name),
        })
      }
    } catch (e) {
      errors.push({ repo: repo.full_name, error: String(e.message || e) })
    }
  }

  const groupedMap = new Map()
  for (const issue of allIssues) {
    if (!groupedMap.has(issue.repo)) groupedMap.set(issue.repo, [])
    groupedMap.get(issue.repo).push(issue)
  }

  const byRepo = [...groupedMap.entries()]
    .map(([repo, issues]) => ({
      repo,
      count: issues.length,
      issues: issues.sort((a, b) => b.updated_at.localeCompare(a.updated_at)),
    }))
    .sort((a, b) => b.count - a.count || a.repo.localeCompare(b.repo))

  const summary = {
    generatedAt: NOW,
    org: ORG,
    repoCount: repos.length,
    reposWithOpenIssues: byRepo.length,
    openIssueCount: allIssues.length,
    byRepo,
    errors,
  }

  const jsonPath = path.join(OUT_DIR, 'open-issues.json')
  const mdPath = path.join(OUT_DIR, 'open-issues.md')
  const rawPath = path.join(OUT_DIR, 'open-issues.raw-repos.json')

  fs.writeFileSync(jsonPath, JSON.stringify(summary, null, 2))
  fs.writeFileSync(mdPath, toMd(summary))
  fs.writeFileSync(rawPath, JSON.stringify(repos.map(r => ({ full_name: r.full_name, private: r.private, archived: r.archived })), null, 2))

  console.log(JSON.stringify({
    ok: true,
    org: ORG,
    repoCount: repos.length,
    reposWithOpenIssues: byRepo.length,
    openIssueCount: allIssues.length,
    errorRepos: errors.length,
    jsonPath,
    mdPath,
  }, null, 2))
}

main()
