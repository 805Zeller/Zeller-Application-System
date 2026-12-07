# Changelog

## [1.0.0] - 2026-12-07

### Added
- Initial `1.0` release of the **Zeller Application System**.
- Integrated full 22-skill `Paramchoudhary/ResumeSkills` suite under `.agents/skills/` (`job-description-analyzer`, `resume-tailor`, `resume-ats-optimizer`, `cover-letter-generator`, `application-form-filler`, and supporting modules).
- Added Google Workspace sync script (`scripts/sync_sources.ps1`) for Base Resume, Accomplishment Bullet Bank, and Job Fit Dashboard.
- Added priority & corporate-domain gate (`scripts/get_application_queue.ps1`) enforcing 6:00 AM – 5:00 PM Pacific operating hours, 50/day application cap with manual override support, 5-minute anti-spam cooldown, aggregator blocking, and `>=90%` -> `>=80%` fit prioritization.
- Added headless LibreOffice ATS `.pdf` and `.docx` document renderer (`scripts/render_document.ps1` + `scripts/ats_template.html`).
- Added post-submission recorder (`scripts/record_submission.ps1`) uploading resumes and cover letters to Google Drive and writing `=HYPERLINK(...)` entries to Columns L, M, and N of the Job Fit Dashboard.
- Added Antigravity workspace rule specification (`GEMINI.md`) and daily scheduled automation template (`automation/sidecar.example.json`).
