# Zeller Application System

**Version:** `1.5` (`v1.5.0`)  
**Author:** `@805Zeller`

An agentic resume-tailoring, ATS-optimization, and automated corporate job application workflow built for Google Antigravity, powered by Google Workspace (`gsheets`, `gdocs`, `gdrive`), LibreOffice headless rendering, and the [Paramchoudhary/ResumeSkills](https://github.com/Paramchoudhary/ResumeSkills) modular skill suite.

---

## Architecture Overview

```mermaid
flowchart LR
    A["Google Docs & Sheet Sync"] --> B["Corporate URL Gate"]
    B -->|"Aggregator Link"| C["Block & Flag for Review"]
    B -->|"Corporate Site / ATS"| D["Job Description Analyzer (Fit %)"]
    D -->|"Priority: Excellent >=90%, then 80-89%"| E["Resume Tailor + ATS Optimizer"]
    E --> F["Cover Letter Generator (When Needed)"]
    F --> G["LibreOffice Headless PDF & DOCX Render"]
    G --> H["Browser Agent Apply (Max 1 / 5 min)"]
    H --> I["Google Drive Upload + Sheet Cols L, M, N"]
```

---

## Core Capabilities (`v1.5`)

- **Corporate-Only Application Gate**: Automatically audits the Job Fit Dashboard and blocks third-party aggregators (`linkedin.com`, `monster.com`, `careerbuilder.com`, `indeed.com`, `builtin.com`, `remotive.com`, `wellfound.com`, `startup.jobs`, `theladders.com`, etc.), ensuring applications are submitted strictly on employer career sites or official corporate ATS portals (Greenhouse, Lever, Ashby, Workday, SmartRecruiters, BambooHR, Eightfold, Oracle Cloud HCM, Polymer).
- **Weighted Fit Scoring & Priority Queue**: Uses `job-description-analyzer` (`70%` required qualifications + `30%` preferred qualifications) to prioritize `Excellent` roles scoring **90%+ fit** first, followed by **80%–89% fit**.
- **Truthful Resume Tailoring & Bullet Interchange**: Combines the candidate's Base Resume with an interchangeable Accomplishment File using `resume-tailor` and `resume-ats-optimizer`, rendering single-column ATS-compliant `.pdf` and `.docx` documents via LibreOffice (`soffice --headless`).
- **On-Demand Cover Letter Generation**: Engages `cover-letter-generator` whenever an application requests a cover letter, rendering matching `.pdf` and `.docx` files.
- **Persistent Candidate Memory**: Stores EEO preferences, start-date defaults, and user-answered custom application questions in `state/candidate_memory.json` (gitignored for privacy) so questions are never asked twice.
- **Anti-Spam & Daily Quota Enforcement**:
  - **Operating Window**: 6:00 AM – 5:00 PM `America/Los_Angeles` daily.
  - **Rate Limit**: Maximum **1 submission every 5 minutes** (`300s` cooldown).
  - **Daily Cap**: Maximum **50 applications per day**, pausing automatically to prompt for manual override once reached.
- **Local Daily Scoring & Tailoring Pipeline (`scripts/run_daily_pipeline.ps1`)**: Syncs unscored corporate jobs, extracts live job descriptions (with Dashboard note fallback), scores via a 4-tier Gemini Flash cascade (`3.5` -> `3.1` -> `3.8` -> `4.0`), locally renders `.pdf` and `.docx` resumes for `>= 80%` matches, and exports a sorted `scores_summary.csv`.
- **Clipboard Q&A Assistant (`scripts/answer_question.ps1`)**: Reads copied application questions from the clipboard, reuses or generates concise answers using `state/answer_cache.json` and the Gemini cascade, and copies the result back to the clipboard.
- **Automated Google Drive Archiving & Dashboard Tracking**: On manual approval, uploads every submitted resume (and cover letter) to Google Drive, marks Column L `Applied`, hyperlinks the resume filename in Column M, and hyperlinks the cover letter filename in Column N.

---

## Repository Structure

```text
Zeller-Application-System/
├── .agents/
│   └── skills/                         # 22 modular ResumeSkills (JD analyzer, tailor, ATS, cover letter, form filler, etc.)
├── automation/
│   ├── new-job-fit-scorer.example.json # 3-hour (6am–6pm) unscored job fit analyzer & scorer config
│   └── sidecar.example.json            # Antigravity scheduled automation config (6am–5pm America/Los_Angeles)
├── scripts/
│   ├── answer_question.ps1             # Clipboard-based Q&A assistant with local answer_cache.json & Gemini cascade
│   ├── ats_template.html               # Single-column Calibri ATS-compliant HTML print template
│   ├── sync_sources.ps1                # Syncs Base Resume, Accomplishment File, and Job Fit Dashboard
│   ├── get_application_queue.ps1       # Enforces operating hours, 50/day quota, 5-min cooldown, and corporate URL check
│   ├── get_unscored_jobs.ps1           # Finds unscored corporate jobs and flags non-corporate links
│   ├── render_document.ps1             # Headless LibreOffice HTML -> PDF & DOCX renderer
│   ├── record_submission.ps1           # Uploads artifacts to Google Drive and updates Sheet Columns L, M, N
│   ├── run_daily_pipeline.ps1          # Local daily scoring, >=80% resume tailoring, and CSV summary pipeline
│   └── save_fit_score.ps1              # Persists fit scores to state/application_log.json
├── state/
│   ├── answer_cache.example.json       # Template for cached Q&A responses used by answer_question.ps1
│   ├── candidate_memory.example.json   # Template for local candidate profile, EEO defaults, and Google IDs
│   └── application_log.example.json    # Template for daily quota, timestamps, and fit-score state
├── CHANGELOG.md
├── GEMINI.md                           # Always-on Antigravity workspace rules
├── README.md
└── VERSION                             # 1.5.0
```

---

## Quick Start

1. **Configure Local State**:
   Copy `state/candidate_memory.example.json` to `state/candidate_memory.json` and `state/application_log.example.json` to `state/application_log.json`, filling in your Google Sheet/Doc/Drive IDs and candidate defaults.
2. **Connect Google Workspace Plugins**:
   Ensure `gsheets`, `gdocs`, and `gdrive` plugins are signed in within Google Antigravity, and LibreOffice is installed at `C:\Program Files\LibreOffice\program\soffice.exe`.
3. **Sync & Inspect Queue**:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\sync_sources.ps1 -RefreshDocs
   powershell -ExecutionPolicy Bypass -File .\scripts\get_application_queue.ps1
   ```
4. **Enable Daily Scheduled Automation**:
   Copy `automation/sidecar.example.json` to `~/.gemini/config/sidecars/daily-resume-auto-apply/sidecar.json` (adjusting absolute paths for your machine) and enable **Daily Resume Tailor & Auto-Applicant** in the Antigravity Automations Dashboard.
