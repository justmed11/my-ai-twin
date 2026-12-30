# Week 2 Day 1: Digital Twin frontend

Next.js App Router frontend following `../../week2/day1.md`, Part 4.

## Run locally

From this folder:

```powershell
npm run dev
```

Open http://localhost:3000. Start the course backend separately on port 8000
to send real chat messages. The frontend posts `message` and `session_id` to
`http://localhost:8000/chat`. Refreshing the page starts a new frontend session,
as in the Day 1 guide.

## Checks

```powershell
npm run lint
npm run build
```

## Windows installation recovery

On this machine, installs exited with Windows access-violation code
`-1073741819`. A fresh install succeeded using Node 22's bundled npm,
one worker thread, and reduced download concurrency. The exact native crash
cause has not been established.

If installation crashes again, open PowerShell in this folder and run:

```powershell
$env:UV_THREADPOOL_SIZE = '1'
& 'C:\Program Files\nodejs\node.exe' `
  'C:\Program Files\nodejs\node_modules\npm\bin\npm-cli.js' `
  ci --maxsockets=1 --no-audit --no-fund --no-progress
Write-Host "Install exit code: $LASTEXITCODE"
```

`npm ci` reinstalls dependencies from `package-lock.json`. Exit code 0 means
success. Keep the lockfile. ESLint 9 is selected to match the installed Next.js
lint plugins' peer requirements; its deprecation notice is not an install error.

## Frontend files

- `components/twin.tsx`: course chat interface, loading/error states, session ID.
- `app/page.tsx`: course heading and 600px chat panel.
- `app/globals.css`: Tailwind import and typing-indicator animations.
- `postcss.config.mjs`: course Tailwind v4 PostCSS integration.

The UI includes accessible input/button labels and small-screen overflow fixes.
Browser checks covered desktop/mobile rendering and chat interactions with
simulated API responses; live backend chat was not verified because port 8000
was unavailable during those checks.
