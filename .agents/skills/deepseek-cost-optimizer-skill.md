---
name: deepseek-cost-optimizer
description: Enforces DeepSeek API cost-minimization rules (prefix caching, token budgets, off-peak scheduling, and concise outputs) across the Zeller Application System pipeline.
---

# DeepSeek Cost Optimizer

Apply these rules on every run when executing `Zeller-Application-System` workflows on DeepSeek models.

## 1. Maximize Prefix Cache Hits ($0.003/1M vs $0.15/1M)
- **Static Context First:** Always load and keep immutable files in the exact same order at the top of context:
  1. `GEMINI.md` workspace rules
  2. Base Resume
  3. Accomplishment File
  4. `state/candidate_memory.json`
- **Variable Context Last:** Append the target Job Description, DOM snapshots, and per-job instructions *only* at the end of the prompt.
- **No Mid-Session Mutation:** Do not rewrite or re-inject the Base Resume or Accomplishment File between jobs in the same batch; reference them from cached context.

## 2. Enforce Output Token Budgets
Output tokens (including reasoning/thinking) are the largest cost driver.
- **Job Fit Scoring (`job-description-analyzer`):** Return compact JSON only (`score`, `tier`, `missing_skills`, `proceed`). Target **under 250 output tokens**.
- **Resume Tailoring (`resume-tailor` + `resume-ats-optimizer`):** Output only the final tailored HTML/JSON payload. Do not include conversational summaries, before/after explanations, or redundant bullet rationales.
- **Cover Letter (`cover-letter-generator`):** Skip completely unless the ATS form explicitly requires a cover letter or `cover_letter_required: true` is flagged. Keep under 350 words.
- **Browser Form Filling:** Do not echo full page DOMs or repeat `candidate_memory.json` back in your response. Output only the next minimal tool action.

## 3. Off-Peak Operating Window
- DeepSeek Peak pricing applies during **01:00–04:00 UTC** and **06:00–10:00 UTC** (2x cost).
- Keep automated runs strictly inside the configured **6:00 AM – 5:00 PM America/Los_Angeles** window (Off-Peak). If a manual run is triggered during Peak UTC hours, warn the user before processing a batch of more than 5 applications.

## 4. Model & Thinking Mode Routing (When Supported by Runner)
- **Use `deepseek-flash` (thinking disabled):** Queue checks, JSON extraction, `candidate_memory.json` lookups, and standard ATS form field mapping.
- **Use `deepseek-flash` (thinking enabled):** `job-description-analyzer`, `resume-tailor`, and `resume-ats-optimizer`.
- **Use `deepseek-v4-pro` (optional):** Only for high-priority `90%+` Excellent-fit roles if manual review flags prose quality issues.