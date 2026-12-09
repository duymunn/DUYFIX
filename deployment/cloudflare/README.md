# DUYFIX v2.3.1 — Cloudflare Workers distribution

**Endpoint:** https://duyfix.duy-munn.workers.dev

**Worker release:** `v0.4-office-convert`. GitHub `main` remains the source of the build. The Worker serves Text-module imports and never fetches GitHub at request time.

## Endpoints

| Route | Delivered script |
|---|---|
| `/w` | `DuyFix.ps1` v2.3.1 (entrypoint; pinned module URLs rewritten to same Worker origin) |
| `/phone` | `DuyFix.PhoneActivation.ps1` v2.2.1 |
| `/repair` | `DuyFix.Repair.ps1` v2.0 |
| `/convert` | `DuyFix.OfficeConvert.ps1` v1.1.0 |
| `/version` | `DUYFIX 2.3.1 \| Cloudflare bundled gateway \| v0.4-office-convert` |

## Cloudflare settings

- GitHub: `duymunn/DUYFIX`, branch `main`.
- Root directory: repository root.
- Build command: **empty**.
- Deploy command: `npx wrangler deploy`.
- `wrangler.toml` imports `deployment/cloudflare/worker.js` and Text modules for `*.ps1`.
- No Cloudflare API token or Office license data is required to serve the Worker.

## Verification

After GitHub commits are pushed, wait until Cloudflare **Workers & Pages → duyfix → Deployments** shows a successful deployment for the new commit. Refresh the dashboard if it still shows a previous release.

1. Check `/version` — it must contain the exact build marker `v0.4-office-convert`.
2. Check `/w` — the first line must be `# DUYFIX-PS1: 2.3.1` and the `/convert` link must point to the same Worker hostname.
3. Check `/convert` — the first line must be `# DUYFIX-OFFICE-CONVERT: 1.1.0`.
4. Check `/phone` and `/repair` version markers before allowing customer use.
5. Run read-only mode on an authorized test PC:

       powershell -nop -c "& ([scriptblock]::Create((irm 'https://duyfix.duy-munn.workers.dev/w'))) -Mode '--dry-run'"

6. Only then run `powershell -nop -c "iex(irm https://duyfix.duy-munn.workers.dev/w)"` on a test machine. Office Convert requires explicit preview, proper licensing and multiple confirmations before any change.

## Important

- An Office SKU migration through Microsoft Office Deployment Tool can uninstall/replace the current suite and may require downloading several GB. It is NOT a simple activation, and no license rights are created by changing editions.
- Never run the Office Convert apply action on a customer machine before verifying backups, Outlook data, entitlement, and installation media.
- The Worker source contains scripts readable by clients; it is **not** a secret vault. It does not protect any credentials embedded in older modules.
- If the gateway is outdated or unavailable, keep using the previously validated GitHub release rather than bypassing version checks.
- To revert Cloudflare, use Cloudflare's Deployment Rollback to a verified version; do not silently alter license scripts.
