/**
 * Creator affiliate attribution for public pages.
 * Amazon Associates: append ?tag= from TDCreatorHandle.amazonTag.
 * Stay22 Let Me Allez: load scripts.stay22.com/letmeallez.js with
 * window.Stay22.params.aid from TDCreatorHandle.stay22AID.
 * Never hardcode or fall back to a Save4Two affiliate ID.
 */
(function (root) {
  const STAY22_SCRIPT_SRC = "https://scripts.stay22.com/letmeallez.js";

  function trimmed(value) {
    return String(value || "").trim();
  }

  function isAmazonStoreHost(hostname) {
    const host = String(hostname || "")
      .replace(/^www\./i, "")
      .toLowerCase();
    if (!host || host === "amzn.to" || host.endsWith(".amzn.to")) return false;
    return /^(?:smile\.)?amazon\.(?:com|ca|de|fr|it|es|nl|se|pl|in|sg|ae|sa|eg|com\.[a-z]{2}|co\.[a-z]{2})$/i.test(host);
  }

  function applyAmazonTag(url, amazonTag) {
    const raw = trimmed(url);
    const tag = trimmed(amazonTag);
    if (!raw || !tag) return raw;
    try {
      const parsed = new URL(raw);
      if (parsed.protocol !== "http:" && parsed.protocol !== "https:") return raw;
      if (!isAmazonStoreHost(parsed.hostname)) return raw;
      if (parsed.searchParams.has("tag")) return raw;
      parsed.searchParams.set("tag", tag);
      return parsed.href;
    } catch {
      return raw;
    }
  }

  function shouldLoadStay22(aid) {
    return trimmed(aid).length > 0;
  }

  function stay22Params(aid) {
    return { aid: trimmed(aid) };
  }

  function syncStay22Loader(win, doc, aid) {
    if (!shouldLoadStay22(aid)) {
      return { loaded: false, injected: false, params: null, src: STAY22_SCRIPT_SRC };
    }
    const params = stay22Params(aid);
    win.Stay22 = win.Stay22 || {};
    win.Stay22.params = Object.assign({}, win.Stay22.params || {}, params);
    const existing =
      typeof doc.querySelector === "function"
        ? doc.querySelector(`script[src="${STAY22_SCRIPT_SRC}"]`)
        : null;
    if (existing) {
      return { loaded: true, injected: false, params, src: STAY22_SCRIPT_SRC };
    }
    const script = doc.createElement("script");
    script.async = true;
    script.src = STAY22_SCRIPT_SRC;
    const scripts = doc.getElementsByTagName("script");
    const first = scripts && scripts[0];
    if (first && first.parentNode) first.parentNode.insertBefore(script, first);
    else if (doc.head && typeof doc.head.appendChild === "function") doc.head.appendChild(script);
    else if (doc.documentElement && typeof doc.documentElement.appendChild === "function") {
      doc.documentElement.appendChild(script);
    }
    return { loaded: true, injected: true, params, src: STAY22_SCRIPT_SRC };
  }

  const api = {
    STAY22_SCRIPT_SRC,
    isAmazonStoreHost,
    applyAmazonTag,
    shouldLoadStay22,
    stay22Params,
    syncStay22Loader,
  };

  if (typeof module !== "undefined" && module.exports) {
    module.exports = api;
  }
  root.Save4TwoAffiliate = api;
})(typeof globalThis !== "undefined" ? globalThis : this);
