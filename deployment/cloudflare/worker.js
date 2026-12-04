// DUYFIX Worker distribution gateway - v0.1 (test deployment only).
// Serves immutable DUYFIX v2.2.1 from reviewed GitHub commit snapshots.
// Does not handle IID/CID, activation, customer data or PITVN credentials.
// Only the three allowlisted script routes are available.
const GITHUB = "https://raw.githubusercontent.com/duymunn/DUYFIX";
const RELEASE = Object.freeze({
  main: "e1ec1d6297b7c3afb38f5a26373e2178c01ed6d2",
  phone: "59bfbba26d7b62e6e4667b3f736212eaa045dcb9",
  repair: "3eeee9cac9ee8631cdab2d241083207a896fb8f2"
});
const FILES = Object.freeze({
  "/w": {
    url: `${GITHUB}/${RELEASE.main}/DuyFix.ps1`,
    marker: "# DUYFIX-PS1: 2.2.1"
  },
  "/phone": {
    url: `${GITHUB}/${RELEASE.phone}/DuyFix.PhoneActivation.ps1`,
    marker: "# DUYFIX-PHONE: 2.2.1"
  },
  "/repair": {
    url: `${GITHUB}/${RELEASE.repair}/DuyFix.Repair.ps1`,
    marker: "# DUYFIX-REPAIR: 2.0"
  }
});

function plainText(body, status = 200) {
  return new Response(body, {
    status,
    headers: {
      "Content-Type": "text/plain; charset=utf-8",
      "X-Content-Type-Options": "nosniff",
      "Cache-Control": status === 200 ? "public, max-age=300" : "no-store"
    }
  });
}

export default {
  async fetch(request) {
    if (request.method !== "GET" && request.method !== "HEAD") {
      return plainText("Method not allowed", 405);
    }

    const url = new URL(request.url);
    if (url.pathname === "/version") {
      return plainText("DUYFIX 2.2.1 | Cloudflare gateway test");
    }
    const file = FILES[url.pathname];
    if (!file) return plainText("Not found", 404);

    try {
      const upstream = await fetch(file.url, {
        headers: { Accept: "text/plain" },
        redirect: "error",
        cf: { cacheTtl: 300, cacheEverything: true }
      });
      if (!upstream.ok) return plainText("DUYFIX temporarily unavailable", 502);
      let source = await upstream.text();
      if (!source.startsWith(file.marker)) {
        return plainText("DUYFIX version check failed", 503);
      }

      if (url.pathname === "/w") {
        // Serve both pinned modules through this Worker too; no raw GitHub
        // URL is needed by the PowerShell client. Keep both version guards.
        for (const [modulePath, workerRoute] of [
          [FILES["/phone"].url, "/phone"],
          [FILES["/repair"].url, "/repair"]
        ]) {
          if (source.split(modulePath).length !== 2) {
            return plainText("DUYFIX module pin mismatch", 503);
          }
          source = source.replace(modulePath, url.origin + workerRoute);
        }
      }

      return request.method === "HEAD" ? plainText("", 200) : plainText(source);
    } catch {
      // Fail closed: never redirect to or execute the moving main branch.
      return plainText("DUYFIX temporarily unavailable", 502);
    }
  }
};
