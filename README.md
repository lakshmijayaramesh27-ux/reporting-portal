# Security Incident Reporting Portal — CyberShield SOC

A modern, responsive cybersecurity incident reporting & SOC dashboard featuring **exact 20 realistic sample incidents**, interactive analytics charts, notifications, investigation management, a **Create Account / Sign In / Logout** authentication system, and a **persistent REST API backend + JSON database** (`data/portal-db.json`) with automatic `LocalStorage` fallback when opened offline via `file://`.

---

## Project Structure

```text
Security-Incident-Portal/
├── index.html          # Complete upgraded UI (HTML5 + internal CSS + organized JS)
├── server.ps1          # Lightweight PowerShell REST API & static file server
├── data/
│   ├── portal-db.json  # Persistent JSON database (exact 20 baseline incidents)
│   └── portal-seed.json# Clean seed copy used for restoring exact 20 sample records
└── README.md           # Documentation & quick-start guide
```

---

## How to Run (With Persistent Backend & Database)

```powershell
powershell -ExecutionPolicy Bypass -File ".\server.ps1"
```

Then open **http://localhost:8080/** in your browser. The topbar status pill shows **DB Connected** when linked to the live REST API (`data/portal-db.json`).

*(You can also double-click `index.html` directly — it automatically falls back to browser `LocalStorage` with the exact same 20 sample incidents.)*

---

## Exact Sample Data Breakdown (Total: 20)

| Status | Count | Category | Count | Severity | Count |
| --- | --- | --- | --- | --- | --- |
| **Open (Reported)** | **6** | Phishing Attack | **5** | Critical | **3** |
| **Under Investigation** | **5** | Malware Attack | **3** | High | **5** |
| **Resolved** | **7** | Unauthorized Access | **4** | Medium | **7** |
| **Closed** | **2** | Data Breach | **2** | Low | **5** |
| **Total** | **20** | Password Attack | **2** | **Total** | **20** |
| | | Network Security Issue | **3** | | |
| | | Other | **1** | | |
| | | **Total** | **20** | | |

---

## REST API Endpoints (`server.ps1`)

| Method & Endpoint | Description |
| --- | --- |
| `GET /api/health` | Health check, DB status & live counts |
| `GET /api/bootstrap` | Loads incidents, notifications, activity log & next ID |
| `GET /api/incidents` | List all incidents |
| `POST /api/incidents` | Create incident, log activity & generate alert notification |
| `PATCH /api/incidents/:id` | Update status, assign investigator, or add investigation note |
| `DELETE /api/incidents/:id` | Delete incident & log activity |
| `POST /api/notifications/read` | Mark all notifications as read |
| `POST /api/reset` | Restore exact 20 sample incidents (`mode: "seed"`) or clear all (`mode: "clear"`) |
| `POST /api/auth/register` | Register a new account |
| `POST /api/auth/login` | Authenticate an existing account |
| `PUT /api/auth/profile` | Update user profile fields |

---

## Key Features

- **Exact 5 KPI Statistic Cards:** Total (`20`), Open (`6`), Under Investigation (`5`), Resolved (`7`), Closed (`2`).
- **Interactive Analytics Charts:** Hover tooltips and click-to-filter across **Category Bar Chart**, **Severity Overview Donut**, **Incident Trend Area Chart**, and **Severity × Status Matrix**.
- **Notifications Bell:** Real-time unread count badge & slide-down alerts panel for new reports and status updates.
- **Investigation Management:** Assign investigators, add timestamped investigation notes, update status, and inspect full activity timelines inside the Incident Details modal.
- **Global Activity Log:** Displayed on both the Dashboard and Incident History pages.
- **Full Auth Preserved:** **Create Account**, **Sign In**, **Logout**, show/hide password toggles, and persistent profile editing.
- **Data Management:** Restore the exact 20 sample incidents or clear all records anytime from the Profile page.
- **CSV Export, Search, Filters & Mobile Drawer:** All existing portal workflows remain fully functional.
# reporting-portal
