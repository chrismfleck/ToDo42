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

{
  const stay22 = actions.resolveSavePageBooking({
    bookingURL: "https://www.stay22.com/allez/roam?aid=x&hotelname=Four%20Seasons",
    bookingLabel: "Book Now",
    fallbackURL: "https://www.instagram.com/reel/x/",
    infer: () => "Book",
  });
  assert.equal(stay22.label, "Book ↗");
}

{
  const reserve = actions.resolveSavePageBooking({
    bookingURL: "https://www.opentable.com/s?term=Lolas%20on%20the%20Water",
    bookingLabel: "Reserve Now",
    fallbackURL: "https://www.instagram.com/reel/x/",
    infer: () => "Reserve",
  });
  assert.equal(reserve.label, "Reserve ↗");
}

{
  const shop = actions.resolveSavePageBooking({
    bookingURL: "https://www.amazon.com/s?k=Le%20Creuset&tag=deena-20",
    bookingLabel: "Shop",
    fallbackURL: "https://www.instagram.com/p/x/",
    infer: () => "Shop",
  });
  assert.equal(shop.label, "Buy ↗");
}

console.log("save item actions tests ok");
