# Yoink — Self-Updating Web & API Data Acquisition Skill

**Yoink** is a general-purpose, self-updating Antigravity / Gemini skill and plugin for acquiring structured data from websites, APIs, YouTube/Whisper transcripts, and archives — with multi-layer caching, rate-limit safety, Chrome CDP passive XHR reading, and an auto-growing `KNOWN_SITES.md` recipe directory.

## Repository Structure

```text
Yoink-Gemini-Skill/
├── plugin.json                        # Antigravity plugin manifest (local & cloud install)
├── setup.ps1                          # Windows installer (Antigravity + Gemini CLI)
├── setup.sh                           # Linux/macOS/Cloud installer
└── skills/
    └── yoink/
        ├── SKILL.md                   # 4-Tier ladder, item resolution, Whisper/CDP playbooks
        └── references/
            └── KNOWN_SITES.md         # Proven site & API recipes
```

## Install

### Option 1: Antigravity Plugin (Local or Cloud)
```bash
agy plugin install https://github.com/BlissVibes/Yoink-Gemini-Skill
```

### Option 2: Direct Skill Install Script
**Windows (PowerShell):**
```powershell
git clone https://github.com/BlissVibes/Yoink-Gemini-Skill.git
cd Yoink-Gemini-Skill
.\setup.ps1
```

**Linux / macOS / Cloud Container:**
```bash
git clone https://github.com/BlissVibes/Yoink-Gemini-Skill.git
cd Yoink-Gemini-Skill
bash ./setup.sh
```

### Option 3: Per-Repo Cloud Auto-Discovery
Copy `skills/yoink/` into any repository's `.agents/skills/yoink/` so cloud Antigravity sessions auto-load Yoink whenever that repo is opened.
