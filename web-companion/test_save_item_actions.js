const assert = require("assert");
const actions = require("./save-item-actions.js");

assert.equal(actions.mapBookingActionLabel("Book Now"), "Book");
assert.equal(actions.mapBookingActionLabel("Book"), "Book");
assert.equal(actions.mapBookingActionLabel("Reserve Now ↗"), "Reserve");
assert.equal(actions.mapBookingActionLabel("Reserve"), "Reserve");
assert.equal(actions.mapBookingActionLabel("Shop"), "Buy");
assert.equal(actions.mapBookingActionLabel("Buy"), "Buy");
assert.equal(actions.mapBookingActionLabel("View"), "");
assert.equal(actions.mapBookingActionLabel("View ↗"), "");
assert.equal(actions.itemBookingKind("", "Shop"), "Buy");
assert.equal(actions.itemBookingKind("", "View"), "");
assert.equal(actions.itemBookingKind("View", "Reserve"), "");

assert.equal(actions.isSocialShareURL("https://www.facebook.com/foo"), true);
assert.equal(actions.isSocialShareURL("https://x.com/foo"), true);
assert.equal(actions.isSocialShareURL("https://www.youtube.com/watch?v=1"), true);
assert.equal(actions.isSocialShareURL("https://www.opentable.com/"), false);

assert.equal(
  actions.resolveSavePageBooking({
    bookingURL: "https://www.opentable.com/",
    bookingLabel: "Reserve Now",
    fallbackURL: "https://www.instagram.com/reel/x/",
    infer: () => "Reserve",
  }).label,
  "Reserve ↗"
);

assert.equal(
  actions.resolveSavePageBooking({
    bookingURL: "",
    bookingLabel: "",
    fallbackURL: "https://www.facebook.com/deena",
    infer: () => "View",
  }),
  null
);

assert.equal(
  actions.resolveSavePageBooking({
    bookingURL: "",
    bookingLabel: "",
    fallbackURL: "https://www.amazon.com/",
    infer: () => "Shop",
  }).label,
  "Buy ↗"
);

assert.equal(
  actions.resolveSavePageBooking({
    bookingURL: "https://example.com/spa",
    bookingLabel: "View",
    fallbackURL: "https://www.instagram.com/reel/x/",
    infer: () => "View",
  }),
  null
);

{
  const tiny = actions.resolveSavePageBooking({
    bookingURL: "",
    bookingLabel: "",
    fallbackURL: "https://www.airbnb.com/rooms/preview-tiny",
    infer: () => "Book",
  });
  assert.equal(tiny.label, "Book ↗");
  assert.equal(tiny.url, "https://www.airbnb.com/rooms/preview-tiny");
}

console.log("save item actions tests ok");
