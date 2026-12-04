# Cloudflare Workers gateway for DUYFIX

**Status: prepared but NOT deployed.** This folder is an optional, standalone delivery route for the existing **DUYFIX v2.2.1**. It does not change `DuyFix.ps1`, `DuyFix.PhoneActivation.ps1`, `DuyFix.Repair.ps1` or `DuyFix.cmd` and does not affect the current customer command.

## Why

Provide a shorter command through a temporary `*.workers.dev` address without requiring a custom domain or VPS. The Cloudflare Worker fetches exact, pinned GitHub commit snapshots and **serves the content**, not a HTTP redirect. The two module URLs embedded in the entrypoint are rewritten to `/phone` and `/repair` on the same Worker domain.

## Set up in Cloudflare dashboard

1. Create/sign in to a free account at https://dash.cloudflare.com/ .
2. Open **Workers & Pages** > **Create application** > **Hello World / Worker** (wording may vary).
3. Choose a Worker name, for example `duyfix`, and complete the creation/deployment.
4. Use **Edit code**, replace the template with the full source of [worker.js](./worker.js), then deploy again.
5. Cloudflare assigns a real address such as `https://duyfix.ACCOUNT-SUBDOMAIN.workers.dev` (placeholder only). Copy the exact address shown in your Cloudflare dashboard.
6. Open `/version` in a browser and check that it prints `DUYFIX 2.2.1 | Cloudflare gateway test`.
7. Test `/w` *as text*, not via execution, on your own PC: use `irm https://YOUR-WORKER-URL/w | Select-Object -First 1` or open `/w` in a browser. The text should start with `# DUYFIX-PS1: 2.2.1`.
8. On an authorized test PC, run the **read-only mode** before activating any real products:

   `powershell -nop -c "& ([scriptblock]::Create((irm 'https://YOUR-WORKER-URL/w'))) -Mode '--dry-run'"`

   In this command, `-Mode '--dry-run'` is passed explicitly to the DUYFIX script block. Do not append `--dry-run` after an `iex(...)` one-liner and assume it reaches DUYFIX.

9. Only after successful read-only checks should you consider a controlled activation test for legitimately licensed products. Do not migrate the customer command until the Cloudflare path passes the same tests as the GitHub path.

### Eventual customer command

After deployment and testing, the command will have the form:

```cmd
powershell -nop -c "iex(irm https://duyfix.YOUR-ACCOUNT.workers.dev/w)"
```

Replace the placeholder with the exact `workers.dev` URL actually assigned by Cloudflare. This repo does not include a live URL yet.

## Available endpoints

| Path | Behavior |
|---|---|
| `/w` | Stable v2.2.1 entrypoint with pinned module URLs rewritten to this gateway |
| `/phone` | Pinned v2.2.1 Windows/Office activation module |
| `/repair` | Pinned v2.0 repair module |
| `/version` | Plain-text version/readiness check |

Other routes return 404. If the upstream script cannot be fetched or a pin/marker is unexpected, the Worker fails closed with an error. It does not fall back to a moving GitHub branch.

## Important limitations and security notes

- The Worker deployment is an **additional alternative**, not a modification of the working GitHub one-liner. The stable path remains available.
- Hiding `github.com` from the typed CMD command **does not hide the public repository, reverse-proxy infrastructure or the downloadable PowerShell source**.
- At present the existing phone module includes a **credential embedded in script source**. A proxy does **not** secure that credential; clients requesting `/phone` can inspect it. It should be treated as exposed and eventually replaced with a suitable server-side workflow (subject to PITVN's terms). Do not add any further secrets to the Worker or public repo.
- A mutable Worker URL becomes a sensitive software distribution point. Restrict Cloudflare account access and enable multifactor authentication. Pin reviewed source commits and verify release contents after any update.
- Never trust or execute code from a newly created endpoint before reading or testing it. If `/version` or script marker is wrong, use the known-good GitHub path instead.
- Free usage and UI details may change; see https://developers.cloudflare.com/workers/platform/limits/ .

## Migrating to a custom domain later

Bind a custom domain to the same Worker when ready. The script itself derives module URLs from the incoming request origin, so no GitHub code change is needed to switch from `workers.dev` to the domain. Leave the original `workers.dev` URL active during transition if customers still use it.

## Rollback

If the Worker has problems, immediately return to the unchanged, reviewed GitHub entrypoint:

```cmd
powershell -nop -c "iex (irm https://raw.githubusercontent.com/duymunn/DUYFIX/main/DuyFix.ps1)"
```