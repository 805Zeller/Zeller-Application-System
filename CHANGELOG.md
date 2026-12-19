# Changelog

## [1.5.0] - 2026-12-18

### Added
- **Local Daily Scoring & Tailoring Pipeline (`scripts/run_daily_pipeline.ps1`)**:
  - Syncs the Job Fit Dashboard CSV (`All Jobs`) read-only into `data/dashboard_raw.json` using the configured Sheet ID from `state/candidate_memory.json`.
  - Fetches live corporate job postings (extracting embedded JSON-LD + visible page text, falling back to Dashboard fit notes when JS-gated).
  - Scores unscored corporate jobs using a 4-tier Gemini API fallback cascade (`gemini-3.5-flash-lite` -> `gemini-3.1-flash-lite` -> `gemini-3.8-flash` -> `gemini-4-hydrogen`).
  - Automatically tailors and renders ATS-clean `.html`, `.pdf`, and `.docx` resumes locally via `scripts/render_document.ps1` for jobs scoring `>= 80%`, and outputs a sorted daily `scores_summary.csv` report.
- **Clipboard Application Q&A Assistant (`scripts/answer_question.ps1`)**:
  - Reads open-ended application questions from the clipboard, matches against a local `state/answer_cache.json` (with Gemini fallback cascade), copies the generated answer back to the clipboard, and optionally saves approved answers to the cache.
- **3-Hour New Job Fit Analyzer & Scorer (`automation/new-job-fit-scorer.example.json`, `scripts/get_unscored_jobs.ps1`, `scripts/save_fit_score.ps1`)**:
  - Added automated 3-hour (6:00 AM – 6:00 PM) unscored corporate job discovery and fit-score persistence.
- **Privacy & Template Updates**:
  - Added `state/answer_cache.example.json` schema template.
  - Updated `.gitignore` to keep `state/base_resume.txt`, `state/answer_cache.json`, and local rule backups out of version control.

### Changed
- **Token-Saving Local-First Rules (`GEMINI.md`)**:
  - Switched default scoring and tailoring rules to lightweight Gemini Flash models with local `.pdf` / `.docx` output, reserving Google Drive uploads, Google Sheets updates, and browser auto-apply for explicit manual requests.

## [1.0.0] - 2026-12-07

### Added
- Initial `1.0` release of the **Zeller Application System**.
- Integrated full 22-skill `Paramchoudhary/ResumeSkills` suite under `.agents/skills/` (`job-description-analyzer`, `resume-tailor`, `resume-ats-optimizer`, `cover-letter-generator`, `application-form-filler`, and supporting modules).
- Added Google Workspace sync script (`scripts/sync_sources.ps1`) for Base Resume, Accomplishment Bullet Bank, and Job Fit Dashboard.
- Added priority & corporate-domain gate (`scripts/get_application_queue.ps1`) enforcing 6:00 AM – 5:00 PM Pacific operating hours, 50/day application cap with manual override support, 5-minute anti-spam cooldown, aggregator blocking, and `>=90%` -> `>=80%` fit prioritization.
- Added headless LibreOffice ATS `.pdf` and `.docx` document renderer (`scripts/render_document.ps1` + `scripts/ats_template.html`).
- Added post-submission recorder (`scripts/record_submission.ps1`) uploading resumes and cover letters to Google Drive and writing `=HYPERLINK(...)` entries to Columns L, M, and N of the Job Fit Dashboard.
- Added Antigravity workspace rule specification (`GEMINI.md`) and daily scheduled automation template (`automation/sidecar.example.json`).
