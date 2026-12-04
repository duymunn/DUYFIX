# DUYFIX 2.2.1 — Cloudflare Workers delivery

**Cloudflare hostname:** `https://duyfix.duy-munn.workers.dev`

**Status:** The Worker is connected to the main DUYFIX repository through Cloudflare Workers Builds. After each GitHub push, confirm the production deployment is successful before testing. No change is made to DUYFIX's Windows/Office activation logic.

## Fix for `DUYFIX temporarily unavailable`

The original gateway v0.1 downloaded immutable GitHub raw files on **each** `/w`, `/phone`, or `/repair` request. A runtime fetch error or non-2xx response caused the generic 502 `DUYFIX temporarily unavailable`. The exact upstream error could not be determined from the original message.

The new gateway v0.2 **bundles** the three existing PowerShell source files at Cloudflare deploy time by using Wrangler Text module imports (`[[rules]]` in `wrangler.toml`). The Worker no longer fetches GitHub at request time. This avoids dependency on GitHub connectivity when a customer runs the tool.

- `deployment/cloudflare/worker.js` imports the existing `DuyFix.ps1`, `DuyFix.PhoneActivation.ps1`, and `DuyFix.Repair.ps1` as text.
- `wrangler.toml` uses `main = "deployment/cloudflare/worker.js"`, plus a `Text` module rule for `**/*.ps1`.
- The Worker validates the expected version markers and pinned module URLs before responding.
- For `/w`, existing pinned module URL strings are rewritten to `https://duyfix.duy-munn.workers.dev/phone` and `/repair` based on the request origin.
- If the GitHub source scripts are changed later, the gateway fails closed when its version or pin checks no longer match. Review and update the gateway release separately.

## Cloudflare deployment

The Cloudflare project `duyfix` has already been connected to the GitHub repository `duymunn/DUYFIX`. Keep the Cloudflare settings:

| Cloudflare build setting | Value |
|---|---|
| GitHub repository | `duymunn/DUYFIX` |
| Production branch | `main` |
| Build command | Leave empty |
| Deploy command | `npx wrangler deploy` |
| Root directory | Repository root |

Cloudflare should automatically create a new build for commits on `main`. Go to **Workers & Pages -> duyfix -> Deployments** to verify all build stages are green. If the latest commit is not deployed, check the Cloudflare build settings / trigger the deployment.

## Verification (in this order)

1. Open `https://duyfix.duy-munn.workers.dev/version` — must return `DUYFIX 2.2.1 | Cloudflare bundled gateway`. If it still says `Cloudflare gateway test`, Cloudflare has not deployed the new Worker yet.
2. Open `https://duyfix.duy-munn.workers.dev/w` — must return PowerShell text beginning with `# DUYFIX-PS1: 2.2.1` and contain rewritten module links under this Worker host. Do not execute yet.
3. Open `/phone` and `/repair` using the same hostname — the source must begin with `# DUYFIX-PHONE: 2.2.1` and `# DUYFIX-REPAIR: 2.0`, respectively.
4. From Administrator PowerShell/CMD on a lab machine, run read-only diagnostic mode first:

   `powershell -nop -c "& ([scriptblock]::Create((irm 'https://duyfix.duy-munn.workers.dev/w'))) -Mode '--dry-run'"`

5. Only after these checks, run menu mode on a test machine with the appropriate license:

   `powershell -nop -c "iex(irm https://duyfix.duy-munn.workers.dev/w)"`

Do not ask customers to change commands until deployment and test-machine checks succeed.

## Safety

- GitHub DUYFIX v2.2.1 continues to work using the existing original command. Its three PowerShell runtime source files and `DuyFix.cmd` have **not** been changed for Cloudflare.
- Cloudflare distribution hides the GitHub link from the short command but does not protect the PowerShell source from inspection.
- The existing phone activation module already contains a credential in source. Packaging the same file into Cloudflare **does not make that credential secure**; any recipient of the PowerShell code can inspect it. Do not add further secrets.
- Lock down Cloudflare account access and use MFA. A Worker deployment can affect every client using its URL.

## Rollback

Use the existing GitHub URL if Cloudflare is unavailable:

   `powershell -nop -c "iex (irm https://raw.githubusercontent.com/duymunn/DUYFIX/main/DuyFix.ps1)"`
