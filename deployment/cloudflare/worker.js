// DUYFIX 2.2.1 | Cloudflare Worker delivery gateway v0.4
// PowerShell sources are bundled at deploy time, not fetched over HTTP at runtime.
import mainScript from "../../DuyFix.ps1";
import phoneScript from "../../DuyFix.PhoneActivation.ps1";
import repairScript from "../../DuyFix.Repair.ps1";
import convertScript from "../../DuyFix.OfficeConvert.ps1";

const GATEWAY_BUILD = "v0.4-office-convert";
const REDUNDANT_DRY_RUN_LINE = "[DONE] DRY RUN - NO SYSTEM CHANGES, NO PITVN REQUESTS.";

const RELEASE = Object.freeze({
  main: { marker: "# DUYFIX-PS1: 2.3.1", code: mainScript },
  phone: { marker: "# DUYFIX-PHONE: 2.2.1", code: phoneScript },
  repair: { marker: "# DUYFIX-REPAIR: 2.0", code: repairScript },
  convert: { marker: "# DUYFIX-OFFICE-CONVERT: 1.1.0", code: convertScript },
});

const PINNED_URLS = Object.freeze({
  phone: "https://raw.githubusercontent.com/duymunn/DUYFIX/59bfbba26d7b62e6e4667b3f736212eaa045dcb9/DuyFix.PhoneActivation.ps1",
  repair: "https://raw.githubusercontent.com/duymunn/DUYFIX/3eeee9cac9ee8631cdab2d241083207a896fb8f2/DuyFix.Repair.ps1",
  convert: "https://raw.githubusercontent.com/duymunn/DUYFIX/8214a038db5fbe0ba787c8ac58e32188e949dbe5/DuyFix.OfficeConvert.ps1",
});

function reply(body, status = 200) {
  return new Response(body, {
    status,
    headers: {
      "Content-Type": "text/plain; charset=utf-8",
      "X-Content-Type-Options": "nosniff",
      "Cache-Control": "no-store, no-cache, must-revalidate",
      "Pragma": "no-cache",
    },
  });
}

function checkScripts() {
  if (mainScript.includes(REDUNDANT_DRY_RUN_LINE)) {
    return "Outdated DUYFIX dry-run message in bundled script";
  }
  if (
    !RELEASE.main.code.startsWith(RELEASE.main.marker) ||
    !RELEASE.phone.code.startsWith(RELEASE.phone.marker) ||
    !RELEASE.repair.code.startsWith(RELEASE.repair.marker) ||
    !RELEASE.convert.code.startsWith(RELEASE.convert.marker)
  ) {
    return "Version mismatch: reviewed DUYFIX 2.2.1 sources required";
  }
  // Main script must contain each pinned module URL exactly once.
  for (const url of Object.values(PINNED_URLS)) {
    if (mainScript.split(url).length !== 2) {
      return "Module pin mismatch: reviewed DUYFIX 2.2.1 sources required";
    }
  }
  return null;
}

export default {
  async fetch(request) {
    if (request.method !== "GET" && request.method !== "HEAD") {
      return reply("Method not allowed", 405);
    }
    const { pathname, origin } = new URL(request.url);

    if (!["/version", "/w", "/phone", "/repair", "/convert"].includes(pathname)) {
      return reply("Not found", 404);
    }

    const error = checkScripts();
    if (error) return reply(error, 503);
    if (pathname === "/version") {
      return reply("DUYFIX 2.3.1 | Cloudflare bundled gateway | " + GATEWAY_BUILD);
    }

    const codes = {
      "/w": mainScript,
      "/phone": phoneScript,
      "/repair": repairScript,
      "/convert": convertScript,
    };
    let code = codes[pathname];

    if (pathname === "/w") {
      // Both submodules now load from this same Cloudflare Workers hostname.
      code = code
        .replace(PINNED_URLS.phone, origin + "/phone")
        .replace(PINNED_URLS.repair, origin + "/repair")
        .replace(PINNED_URLS.convert, origin + "/convert");
    }
    return request.method === "HEAD" ? reply("") : reply(code);
  },
};
