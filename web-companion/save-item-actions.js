/**
 * /save item-page first-row booking vs View rules.
 * List cards keep venueAction / inferVenueLabel unchanged.
 */
(function (root) {
  const SOCIAL_HOSTS = [
    "instagram.com",
    "instagr.am",
    "tiktok.com",
    "facebook.com",
    "fb.com",
    "fb.watch",
    "twitter.com",
    "x.com",
    "youtube.com",
    "youtu.be",
    "reddit.com",
    "pinterest.com",
    "pin.it",
    "threads.net",
  ];

  function stripLabel(raw) {
    return String(raw || "").replace(/\s*↗\s*$/u, "").trim();
  }

  function isSocialShareURL(url) {
    const raw = String(url || "").trim();
    if (!raw) return false;
    try {
      const host = new URL(raw, "https://example.com").hostname.replace(/^www\./i, "").toLowerCase();
      return SOCIAL_HOSTS.some((d) => host === d || host.endsWith(`.${d}`));
    } catch {
      return /(?:^|\/\/)(?:www\.)?(?:instagram\.com|instagr\.am|tiktok\.com|facebook\.com|fb\.com|twitter\.com|x\.com|youtube\.com|youtu\.be|reddit\.com|pinterest\.com|pin\.it|threads\.net)\b/i.test(raw);
    }
  }

  function mapBookingActionLabel(raw) {
    const text = stripLabel(raw).toLowerCase();
    if (!text) return "";
    if (/^book(\s+now)?$/.test(text)) return "Book";
    if (/^reserve(\s+now)?$/.test(text)) return "Reserve";
    if (/^(shop|buy)(\s+now)?$/.test(text)) return "Buy";
    return "";
  }

  function itemBookingKind(explicitLabel, inferred) {
    const trimmed = stripLabel(explicitLabel);
    if (trimmed) return mapBookingActionLabel(trimmed);
    if (inferred === "Shop") return "Buy";
    if (inferred === "Reserve") return "Reserve";
    if (inferred === "Book") return "Book";
    return "";
  }

  function resolveSavePageBooking(opts) {
    const bookingURL = String(opts?.bookingURL || "").trim();
    const bookingLabel = opts?.bookingLabel;
    const fallbackURL = String(opts?.fallbackURL || "").trim();
    const mapped = mapBookingActionLabel(bookingLabel);
    let url = bookingURL;
    if (!url) {
      if (!fallbackURL) return null;
      if (isSocialShareURL(fallbackURL) && !mapped) return null;
      url = fallbackURL;
    } else if (isSocialShareURL(url) && !mapped) {
      return null;
    }
    const inferred = typeof opts?.infer === "function" ? opts.infer(url) : opts?.inferredLabel;
    const kind = itemBookingKind(bookingLabel, inferred);
    if (!kind || !url) return null;
    return { url, label: `${kind} ↗` };
  }

  const api = {
    isSocialShareURL,
    mapBookingActionLabel,
    itemBookingKind,
    resolveSavePageBooking,
  };
  if (typeof module === "object" && module.exports) module.exports = api;
  root.Save4TwoSaveItemActions = api;
})(typeof globalThis !== "undefined" ? globalThis : this);
