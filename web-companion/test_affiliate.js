#!/usr/bin/env node
"use strict";

const assert = require("assert/strict");
const affiliate = require("./affiliate.js");

const TAG = "deena-20";

function check(name, actual, expected) {
  assert.equal(actual, expected, name);
}

check(
  "adds tag when missing on amazon.com",
  affiliate.applyAmazonTag("https://www.amazon.com/dp/B0DEMO", TAG),
  "https://www.amazon.com/dp/B0DEMO?tag=deena-20"
);
check(
  "adds tag on amazon.co.uk",
  affiliate.applyAmazonTag("https://www.amazon.co.uk/dp/B0UK", TAG),
  "https://www.amazon.co.uk/dp/B0UK?tag=deena-20"
);
check(
  "adds tag on smile.amazon.com",
  affiliate.applyAmazonTag("https://smile.amazon.com/dp/B0SMILE", TAG),
  "https://smile.amazon.com/dp/B0SMILE?tag=deena-20"
);
check(
  "adds tag on amazon.ca",
  affiliate.applyAmazonTag("https://www.amazon.ca/dp/B0CA", TAG),
  "https://www.amazon.ca/dp/B0CA?tag=deena-20"
);
check(
  "preserves an explicit tag",
  affiliate.applyAmazonTag("https://www.amazon.com/dp/B0DEMO?tag=pasted-20&psc=1", TAG),
  "https://www.amazon.com/dp/B0DEMO?tag=pasted-20&psc=1"
);
check(
  "skips amzn.to short links",
  affiliate.applyAmazonTag("https://amzn.to/abc123", TAG),
  "https://amzn.to/abc123"
);
check(
  "skips non-Amazon URLs",
  affiliate.applyAmazonTag("https://www.airbnb.com/rooms/1", TAG),
  "https://www.airbnb.com/rooms/1"
);
check(
  "skips amazonaws",
  affiliate.applyAmazonTag("https://s3.amazonaws.com/bucket/obj", TAG),
  "https://s3.amazonaws.com/bucket/obj"
);
check(
  "skips when amazonTag is empty",
  affiliate.applyAmazonTag("https://www.amazon.com/dp/B0DEMO", ""),
  "https://www.amazon.com/dp/B0DEMO"
);
check(
  "skips when amazonTag is whitespace",
  affiliate.applyAmazonTag("https://www.amazon.com/dp/B0DEMO", "  "),
  "https://www.amazon.com/dp/B0DEMO"
);

assert.equal(affiliate.shouldLoadStay22(""), false);
assert.equal(affiliate.shouldLoadStay22("   "), false);
assert.equal(affiliate.shouldLoadStay22(null), false);
assert.equal(affiliate.shouldLoadStay22("deena-aid"), true);
assert.equal(affiliate.STAY22_SCRIPT_SRC, "https://scripts.stay22.com/letmeallez.js");
assert.deepEqual(affiliate.stay22Params(" deena-aid "), { aid: "deena-aid" });

function mockDoc() {
  const nodes = [];
  const first = { parentNode: { insertBefore(el) { nodes.push(el); } } };
  return {
    nodes,
    createElement() {
      return { async: false, src: "" };
    },
    getElementsByTagName(tag) {
      return tag === "script" ? [first] : [];
    },
    querySelector(sel) {
      return nodes.find((el) => sel.includes(el.src)) || null;
    },
  };
}

{
  const win = {};
  const doc = mockDoc();
  const skipped = affiliate.syncStay22Loader(win, doc, "");
  assert.equal(skipped.loaded, false);
  assert.equal(skipped.injected, false);
  assert.equal(doc.nodes.length, 0);
  assert.equal(win.Stay22, undefined);
}

{
  const win = {};
  const doc = mockDoc();
  const first = affiliate.syncStay22Loader(win, doc, "deena-aid");
  assert.equal(first.loaded, true);
  assert.equal(first.injected, true);
  assert.equal(win.Stay22.params.aid, "deena-aid");
  assert.equal(doc.nodes.length, 1);
  assert.equal(doc.nodes[0].src, affiliate.STAY22_SCRIPT_SRC);
  assert.equal(doc.nodes[0].async, true);

  const second = affiliate.syncStay22Loader(win, doc, "deena-aid");
  assert.equal(second.loaded, true);
  assert.equal(second.injected, false);
  assert.equal(doc.nodes.length, 1);
}

{
  const rewritten = affiliate.rewriteStay22Allez(
    "https://www.stay22.com/allez/roam?aid=other-aid&hotelname=Four%20Seasons&address=Miami&campaign=other",
    "DeenaAID"
  );
  const parsed = new URL(rewritten);
  assert.equal(parsed.searchParams.get("aid"), "deenaaid");
  assert.equal(parsed.searchParams.get("hotelname"), "Four Seasons");
  assert.equal(parsed.searchParams.get("campaign"), "other");
}

{
  const fallback = affiliate.rewriteStay22Allez(
    "https://www.stay22.com/allez/roam?aid=other-aid&hotelname=Four%20Seasons&address=Miami",
    ""
  );
  const parsed = new URL(fallback);
  assert.equal(parsed.hostname, "www.booking.com");
  assert.equal(parsed.searchParams.get("ss"), "Four Seasons Miami");
  assert.equal(parsed.searchParams.get("aid"), null);
}

{
  const fromLink = affiliate.rewriteStay22Allez(
    "https://www.stay22.com/allez/booking?aid=other&link=" +
      encodeURIComponent("https://www.booking.com/hotel/us/four-seasons.html"),
    ""
  );
  assert.equal(fromLink, "https://www.booking.com/hotel/us/four-seasons.html");
}

{
  const search = affiliate.attributeAmazon(
    "https://www.amazon.com/s?k=Le+Creuset&tag=other-20",
    "deena-20"
  );
  assert.equal(new URL(search).searchParams.get("tag"), "deena-20");
}

{
  const stripped = affiliate.attributeAmazon(
    "https://www.amazon.com/s?k=Le+Creuset&tag=other-20",
    ""
  );
  assert.equal(new URL(stripped).searchParams.get("tag"), null);
}

{
  const product = affiliate.attributeAmazon(
    "https://www.amazon.com/dp/B0DEMO?tag=pasted-20&psc=1",
    "deena-20"
  );
  assert.equal(product, "https://www.amazon.com/dp/B0DEMO?tag=pasted-20&psc=1");
}

{
  const credited = affiliate.attributeCreatorLinks(
    "https://www.stay22.com/allez/roam?aid=other-aid&hotelname=Four%20Seasons",
    { stay22AID: "page-aid", amazonTag: "deena-20" }
  );
  assert.equal(new URL(credited).searchParams.get("aid"), "page-aid");
}

console.log("affiliate tests ok");
