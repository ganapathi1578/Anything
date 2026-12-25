# ANYTHING — Hackathon Demonstration Guide

## 1. Fresh Start & Adaptive Value
1. Launch ANYTHING — zero fabricated user data; calm empty state with Capture CTA.
2. Open **Capture (+)** -> **Paste text** (or tap **Try optional sample data**).
3. Select **Restaurant Receipt #1** (`Udupi Upahar`, ₹309.75) -> **Organize**.
   - Generates a live **Expenses** workspace using `AnythingSpec` compiled to **A2UI v1.0** and rendered via official `a2ui_flutter`.
4. Add **Restaurant Receipt #2** (`Sri Krishna Darshini`, ₹330.00).
   - Reuses the existing **Expenses** workspace and updates the deterministic total to **₹639.75** instead of creating a duplicate app.
5. Paste **Restaurant Receipt #2** again.
   - SHA-256 content hash detects the exact duplicate and skips duplicate records.

## 2. College Timetable + Conflict Detection + Exam Prep
1. Import **College Timetable** sample.
   - Shows weekly schedule and automatically highlights the **Tuesday 10:30–11:00 overlap** (Operating Systems vs Special Seminar).
2. Import **Exam Syllabus** sample.
   - Generates hierarchical checklist with live completion progress bar.
   - Tap **Link Timetable / Find Study Slots** to compute deterministic free study slots across Mon–Fri.

## 3. Small Business Khata & Unknown Domain
1. Import **Shop Khata Register** -> verified customer balances (`Ramesh Kumar ₹350`, `Sita Devi ₹500`, `Arjun Patel ₹680`, `Meena Rao ₹0`).
2. Import **Terrace Garden Seed Log** -> unfamiliar domain infers a 7-column editable table automatically.

## 4. Contextual Comments, Undo, Themes & Indian Languages
1. Long-press (or tap `⋮`) on any generated component -> **Comment** -> `"Show this as a pie chart"` or `"exclude food"`.
   - Only that component updates; unrelated components stay untouched.
2. Tap **Undo** to restore the previous `AnythingSpec` revision.
3. Open **Settings** -> switch **Light / Dark / AMOLED**, accent color, density, font size, corner radius, and language (**English / తెలుగు / हिन्दी**) at **₹0.00 API cost**.

## 5. Sarvam AI Mode & ₹100 Credit Protection
1. Copy `.env.example` to `backend/.env` and add your `SARVAM_API_KEY` locally.
2. Set `ANYTHING_MODE=sarvam` and `ANYTHING_ALLOW_LIVE_SARVAM=true` only when ready for live calls.
3. Start backend:
   ```powershell
   cd backend
   uv run uvicorn app.main:app --host 0.0.0.0 --port 8000
   ```
4. View **Settings -> AI & Credit Budget** to inspect per-product caps (₹60 dev ceiling / ₹40 demo reserve), pause paid calls, or reconcile against the Sarvam dashboard.
