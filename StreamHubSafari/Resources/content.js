// StreamHub's Safari extension: a YouTube video link that opened Safari from another app (Messages,
// Discord, email) goes to StreamHub. YouTube you browse in Safari is left alone: only a page that
// starts a fresh tab, with nothing before it, is handed over.
(() => {
  const STAY = "streamhub-stay";
  if (location.hash.includes(STAY) || sessionStorage.getItem(STAY)) {
    sessionStorage.setItem(STAY, "1");
    return;
  }
  // opened from outside Safari: the tab's first page, not reached from another page
  if (history.length > 1 || document.referrer) return;

  const u = new URL(location.href);
  const id =
    u.pathname === "/watch"
      ? u.searchParams.get("v")
      : (/^\/(?:shorts|live|embed)\/([\w-]{11})/.exec(u.pathname) || [])[1] ||
        (u.hostname === "youtu.be" ? u.pathname.slice(1, 12) : null);
  if (!id || !/^[\w-]{11}$/.test(id)) return;

  const link = "https://www.youtube.com/watch?v=" + id;
  const open = () => {
    location.href = "streamhub://open?url=" + encodeURIComponent(link);
  };

  // stop YouTube's page from loading and playing here
  try {
    window.stop();
  } catch {}
  const show = () => {
    document.documentElement.innerHTML =
      '<head><meta name="viewport" content="width=device-width,initial-scale=1"><title>StreamHub</title></head>' +
      '<body style="margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;' +
      'background:#0f0f0f;color:#f1f1f1;font:17px -apple-system,system-ui,sans-serif;text-align:center">' +
      '<div style="padding:24px"><div style="font-size:20px;font-weight:600;margin-bottom:8px">Opening in StreamHub…</div>' +
      '<div style="color:#aaa;margin-bottom:24px">If Safari asks, tap Open.</div>' +
      '<button id="sh-open" style="font:inherit;font-weight:600;border:0;border-radius:20px;padding:10px 20px;' +
      'background:#f1f1f1;color:#0f0f0f">Open in StreamHub</button>' +
      '<div style="margin-top:20px"><a id="sh-stay" href="#" style="color:#aaa">Watch here instead</a></div></div></body>';
    document.getElementById("sh-open").addEventListener("click", open);
    document.getElementById("sh-stay").addEventListener("click", (e) => {
      e.preventDefault();
      sessionStorage.setItem(STAY, "1");
      location.replace(link + "#" + STAY);
    });
  };
  if (document.documentElement) show();
  else document.addEventListener("readystatechange", show, { once: true });
  open();
})();
