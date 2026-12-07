# Zeller Application System — Agent Rules (`GEMINI.md`)

**Version:** `1.0.0`

These rules are **always active** for every interactive session and scheduled automation run in this workspace.

## Cost Optimization (DeepSeek)
- Always load and follow `.agents/skills/deepseek-cost-optimizer/SKILL.md` for all scoring, tailoring, and browser-apply sessions.
- Keep static context (`GEMINI.md`, Base Resume, Accomplishment File, `state/candidate_memory.json`) at the top of context and append variable job descriptions at the end to preserve DeepSeek prefix caching.

## 1. Candidate Profile & Persistent Memory

All candidate contact information, EEO/demographic defaults, availability defaults, learned application Q&A, and Google Workspace resource IDs are stored locally in `state/candidate_memory.json` (gitignored to protect personal data; see `state/candidate_memory.example.json` for schema).

- **Before filling any application**: Always read `state/candidate_memory.json`, `data/base_resume.md`, and `data/accomplishments.md`.
- **Unknown Question Rule**:
  - Never fabricate or guess answers that cannot be truthfully inferred from `data/base_resume.md`, `data/accomplishments.md`, or `state/candidate_memory.json`.
  - If an application asks an unanswerable question, record it in `state/pending_questions.json`, pause submission of that single application, and submit the question to the user.
  - Whenever the user provides an answer, immediately commit it to `state/candidate_memory.json` (`learned_qa`) so it is remembered permanently across future sessions.

## 2. Google Workspace Sources & Destinations

Read resource IDs from `state/candidate_memory.json` (`resources`):
- **Job Fit Dashboard (Google Sheet)**: `resources.job_fit_dashboard_sheet_id` (Tab: `resources.job_fit_dashboard_tab`)
  - Column A: `Fit` (`Excellent`, `Good`, `Tangential`)
  - Column K: `Apply link`
  - Column L: `Status` -> Set to `Applied` upon confirmed application submission
  - Column M: `Tailored version` -> Set to `=HYPERLINK("<drive_url>", "<resume_filename>")`
  - Column N: `Cover letter` -> If a cover letter is generated, set to `=HYPERLINK("<drive_url>", "<cover_letter_filename>")`
- **Base Resume (Google Doc)**: `resources.base_resume_doc_id` (cached locally at `data/base_resume.md`)
- **Accomplishment Bullet Bank (Google Doc / DOCX)**: `resources.accomplishments_doc_id` (cached locally at `data/accomplishments.md`)
- **Google Drive Upload Folder**: `resources.google_drive_folder_id` under `resources.google_drive_account`

## 3. Mandatory Guardrails & Operating Rules

1. **Operating Hours**: Operate **only between 6:00 AM and 5:00 PM Pacific Time (`America/Los_Angeles`) daily**. Stop submitting applications at 5:00 PM PT unless manually overridden.
2. **Daily Quota**: Maximum **50 applications per calendar day** (tracked in `state/application_log.json`). Once 50 applications have been sent for the day, stop and prompt the user (manual override supported via `manual_override_date` / `manual_override_extra_quota` in `state/application_log.json`).
3. **Anti-Spam Rate Limit**: Never submit more than **1 application every 5 minutes** (minimum 300 seconds between submissions). Use the Antigravity `schedule` timer tool (`DurationSeconds: 300`) when waiting between applications — never shell `sleep`.
4. **Corporate Job Sites ONLY**:
   - Only apply on the employer's corporate website or official corporate ATS (`greenhouse.io`, `lever.co`, `ashbyhq.com`, `myworkdayjobs.com` / `myworkdaysite.com`, `smartrecruiters.com`, `bamboohr.com`, `eightfold.ai`, `polymer.co`, `oraclecloud.com`, `icims.com`, `workforcenow.adp.com`, etc.).
   - **NEVER** apply via `linkedin.com`, `monster.com`, `careerbuilder.com`, `indeed.com`, `builtin.com`/`builtinla.com`/`builtinsf.com`, `theladders.com`, `remotive.com`, `startup.jobs`, `wellfound.com`, `weworkremotely.com`, `simplify.jobs`, `jobicy.com`, `stillopen.work`, or any other aggregator. Notify the user whenever a row has a non-corporate link.
5. **Priority Order**:
   - **Priority 1 (Top)**: `Fit == "Excellent"` AND `job-description-analyzer` Fit Score **>= 90%**.
   - **Priority 2**: `Fit == "Excellent"` AND `job-description-analyzer` Fit Score **80% – 89%**.
   - **Priority 3** (after `Excellent` roles are complete): `Fit == "Good"` scoring **>= 90%**, then **80% – 89%**.

## 4. End-to-End Per-Job Execution Pipeline

For each eligible corporate job in priority order:
1. **Analyze & Score**: Read `.agents/skills/job-description-analyzer/SKILL.md`. Inspect the corporate job description and score fit % against `data/base_resume.md` + `data/accomplishments.md`. Save report to `output/analyses/` and score to `state/application_log.json` (`fit_scores`).
2. **Tailor & ATS-Optimize Resume**: Read `.agents/skills/resume-tailor/SKILL.md` and `.agents/skills/resume-ats-optimizer/SKILL.md`. Truthfully tailor summary, skills order, and interchangeable bullets from `data/base_resume.md` and `data/accomplishments.md`. Render ATS-clean `.pdf` and `.docx` via `scripts/render_document.ps1`.
3. **Cover Letter (When Requested by Application)**: Read `.agents/skills/cover-letter-generator/SKILL.md`, generate a tailored 250–400 word cover letter, and render `.pdf` and `.docx` via `scripts/render_document.ps1`.
4. **Stage & Apply via Browser Subagent**:
   - Copy the tailored resume PDF (and cover letter PDF if needed) to `<Artifact Directory Path>/browser_sandbox/uploads/<filename>`.
   - Invoke `browser` subagent (using `.agents/skills/application-form-filler/SKILL.md` principles and `state/candidate_memory.json` facts) to complete and submit the corporate application.
   - Respect login gates and CAPTCHAs/anti-bot gates: if one appears, pause cleanly and notify the user.
5. **Upload to Google Drive & Update Sheet**:
   - Run `scripts/record_submission.ps1` to upload the resume (and cover letter if created) to Google Drive, mark Column L `Applied`, and write the Drive hyperlinks into Column M (and Column N for cover letters).
