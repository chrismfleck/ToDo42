/**
 * Anonymous ?view= and /save?pair= may only open hidden public pairs.
 * iOS createInvite() uses UUID() (RFC 4122 version 4). Option A public
 * clones use PublicPairIdentity.uuid5 (version 5). TDPair has no public flag.
 */
(function (root) {
  function stripPairPrefix(id) {
    return String(id || "").replace(/^pair-/i, "").trim();
  }

  function uuidVersion(id) {
    const hex = stripPairPrefix(id).replace(/-/g, "");
    if (!/^[0-9a-f]{32}$/i.test(hex)) return 0;
    return parseInt(hex[12], 16);
  }

  function isHiddenPublicPairID(id) {
    return uuidVersion(id) === 5;
  }

  function allowsAnonymousPublicAccess(id) {
    const raw = stripPairPrefix(id);
    if (!raw) return false;
    if (raw.toLowerCase() === "demo-pair") return true;
    return isHiddenPublicPairID(raw);
  }

  const api = {
    stripPairPrefix,
    uuidVersion,
    isHiddenPublicPairID,
    allowsAnonymousPublicAccess,
  };

  if (typeof module !== "undefined" && module.exports) {
    module.exports = api;
  }
  root.Save4TwoPairPrivacy = api;
})(typeof globalThis !== "undefined" ? globalThis : this);
