// Run with: scripts/run_test_booking_link.sh
// (concatenates ToDo42/BookingLinkBuilder.swift with this file)
import Foundation

var failed = 0
func expect(_ condition: Bool, _ name: String) {
    if condition {
        print("PASS \(name)")
    } else {
        failed += 1
        print("FAIL \(name)")
    }
}

func expectEqual(_ got: String?, _ want: String, _ name: String) {
    if got == want {
        print("PASS \(name)")
    } else {
        failed += 1
        print("FAIL \(name) got=\(got ?? "nil") want=\(want)")
    }
}

func query(_ url: String?, _ name: String) -> String? {
    guard let url, let items = URLComponents(string: url)?.queryItems else { return nil }
    return items.first(where: { $0.name == name })?.value
}

func hostPath(_ url: String?) -> String? {
    guard let url, let parsed = URL(string: url) else { return nil }
    return "\(parsed.host ?? "")\(parsed.path)"
}

expectEqual(
    BookingLinkBuilder.cleanSearchTitle("Lola's on the Water on OpenTable -"),
    "Lola's on the Water",
    "Drops trailing on OpenTable"
)
expectEqual(
    BookingLinkBuilder.cleanSearchTitle("Four Seasons Miami | Booking.com"),
    "Four Seasons Miami",
    "Drops trailing Booking.com after separator"
)
expectEqual(
    BookingLinkBuilder.cleanSearchTitle("Lola's on the Water"),
    "Lola's on the Water",
    "Keeps on-the-Water in the name"
)

let miami = BookingLinkBuilder.Place(latitude: 25.7617, longitude: -80.1918, locality: "Miami")

let stay22 = BookingLinkBuilder.bookingURL(
    pill: "Book Now",
    title: "Four Seasons Miami",
    originalLink: "https://www.instagram.com/reel/abc/",
    place: miami,
    stay22AID: "DeenaAID",
    amazonTag: "",
    creatorHandle: "deena-fleck"
)
expect(hostPath(stay22) == "www.stay22.com/allez/roam", "Book Now Stay22 path")
expectEqual(query(stay22, "aid"), "deenaaid", "Stay22 aid is lowercased")
expectEqual(query(stay22, "hotelname"), "Four Seasons Miami", "Stay22 hotelname")
expectEqual(query(stay22, "address"), "Four Seasons Miami", "Stay22 address skips duplicate locality")
expectEqual(query(stay22, "lat"), "25.7617", "Stay22 lat")
expectEqual(query(stay22, "lng"), "-80.1918", "Stay22 lng")
expectEqual(query(stay22, "campaign"), "deena_fleck", "Campaign replaces hyphens")

let noCoords = BookingLinkBuilder.bookingURL(
    pill: "Book Now",
    title: "Four Seasons",
    originalLink: "",
    place: BookingLinkBuilder.Place(locality: "Miami"),
    stay22AID: "abc",
    amazonTag: "",
    creatorHandle: "deena"
)
expect(query(noCoords, "lat") == nil && query(noCoords, "lng") == nil, "Omits lat/lng when unknown")
expectEqual(query(noCoords, "address"), "Four Seasons Miami", "Address is title plus locality")

let bookingFallback = BookingLinkBuilder.bookingURL(
    pill: "Book Now",
    title: "Four Seasons",
    originalLink: "",
    place: BookingLinkBuilder.Place(locality: "Miami"),
    stay22AID: "",
    amazonTag: "",
    creatorHandle: "deena"
)
expect(hostPath(bookingFallback) == "www.booking.com/searchresults.html", "No Stay22 ID uses Booking.com search")
expectEqual(query(bookingFallback, "ss"), "Four Seasons Miami", "Booking.com ss term")

let reusedAirbnb = BookingLinkBuilder.bookingURL(
    pill: "Book Now",
    title: "Tiny home",
    originalLink: "https://www.airbnb.com/rooms/123",
    place: nil,
    stay22AID: "abc",
    amazonTag: "",
    creatorHandle: "deena"
)
expectEqual(reusedAirbnb, "https://www.airbnb.com/rooms/123", "Book Now reuses Airbnb original")

let reserve = BookingLinkBuilder.bookingURL(
    pill: "Reserve Now",
    title: "Lola's on the Water on OpenTable -",
    originalLink: "https://www.instagram.com/reel/x/",
    place: BookingLinkBuilder.Place(locality: "Fort Lauderdale"),
    stay22AID: "",
    amazonTag: "",
    creatorHandle: ""
)
expect(hostPath(reserve) == "www.opentable.com/s", "Reserve Now OpenTable /s")
expectEqual(query(reserve, "term"), "Lola's on the Water Fort Lauderdale", "OpenTable term is title plus locality")

let reusedOpenTable = BookingLinkBuilder.bookingURL(
    pill: "Reserve Now",
    title: "Lola's",
    originalLink: "https://www.opentable.com/r/lolas-on-the-water",
    place: nil,
    stay22AID: "",
    amazonTag: "",
    creatorHandle: ""
)
expectEqual(
    reusedOpenTable,
    "https://www.opentable.com/r/lolas-on-the-water",
    "Reserve Now reuses OpenTable original"
)

let shop = BookingLinkBuilder.bookingURL(
    pill: "Shop",
    title: "Le Creuset Dutch Oven",
    originalLink: "https://www.instagram.com/p/x/",
    place: nil,
    stay22AID: "",
    amazonTag: "deena-20",
    creatorHandle: "deena"
)
expect(hostPath(shop) == "www.amazon.com/s", "Shop Amazon /s")
expectEqual(query(shop, "k"), "Le Creuset Dutch Oven", "Amazon k is clean title")
expectEqual(query(shop, "tag"), "deena-20", "Amazon tag from creator")

let shopNoTag = BookingLinkBuilder.bookingURL(
    pill: "Shop",
    title: "Le Creuset Dutch Oven",
    originalLink: "",
    place: nil,
    stay22AID: "",
    amazonTag: "",
    creatorHandle: ""
)
expect(query(shopNoTag, "tag") == nil, "Amazon search has no tag when creator has none")

let reusedAmazon = BookingLinkBuilder.bookingURL(
    pill: "Shop",
    title: "Le Creuset",
    originalLink: "https://www.amazon.com/dp/B0DEMO",
    place: nil,
    stay22AID: "",
    amazonTag: "deena-20",
    creatorHandle: "deena"
)
expect(reusedAmazon?.contains("/dp/B0DEMO") == true, "Shop reuses Amazon product URL")
expectEqual(query(reusedAmazon, "tag"), "deena-20", "Shop adds tag to reused Amazon URL")

expect(
    BookingLinkBuilder.shouldReplace(current: "", lastGenerated: "", originalLink: ""),
    "Empty field is replaceable"
)
expect(
    BookingLinkBuilder.shouldReplace(
        current: stay22 ?? "",
        lastGenerated: stay22 ?? "",
        originalLink: ""
    ),
    "Last generated URL is replaceable"
)
expect(
    BookingLinkBuilder.shouldReplace(
        current: "https://www.opentable.com/s?term=Lolas",
        lastGenerated: "https://www.opentable.com/s?term=Lolas",
        originalLink: ""
    ),
    "Matching last-generated search URL is replaceable"
)
expect(
    !BookingLinkBuilder.shouldReplace(
        current: "https://www.opentable.com/s?term=Lolas",
        lastGenerated: "",
        originalLink: ""
    ),
    "A search URL with no last-generated match is not auto-replaceable"
)
expect(
    !BookingLinkBuilder.shouldReplace(
        current: "https://www.opentable.com/r/lolas-on-the-water",
        lastGenerated: "",
        originalLink: "https://www.instagram.com/reel/x/"
    ),
    "Pasted OpenTable restaurant page is not overwritten"
)

let switched = BookingLinkBuilder.applyPill(
    "Reserve Now",
    currentURL: stay22 ?? "",
    lastGenerated: stay22 ?? "",
    title: "Lola's on the Water",
    originalLink: "",
    place: BookingLinkBuilder.Place(locality: "Fort Lauderdale"),
    stay22AID: "abc",
    amazonTag: "",
    creatorHandle: "deena"
)
expect(switched?.url.contains("opentable.com/s") == true, "Switching pills replaces auto-fill")

let typed = BookingLinkBuilder.applyPill(
    "Shop",
    currentURL: "https://www.example.com/menu",
    lastGenerated: stay22 ?? "",
    title: "Lola's",
    originalLink: "",
    place: nil,
    stay22AID: "",
    amazonTag: "deena-20",
    creatorHandle: "deena"
)
expect(typed == nil, "Does not overwrite a typed/pasted booking URL")

let cleared = BookingLinkBuilder.applyPill(
    "",
    currentURL: stay22 ?? "",
    lastGenerated: stay22 ?? "",
    title: "Four Seasons",
    originalLink: "",
    place: miami,
    stay22AID: "abc",
    amazonTag: "",
    creatorHandle: "deena"
)
expectEqual(cleared?.url, "", "Clearing the pill clears an auto-filled link")

let strippedStay22 = BookingLinkBuilder.withoutForeignAffiliate(
    "https://www.stay22.com/allez/roam?aid=other-aid&hotelname=Four%20Seasons&address=Miami"
)
expect(hostPath(strippedStay22) == "www.booking.com/searchresults.html", "Saved public Stay22 becomes Booking.com search")
expectEqual(query(strippedStay22, "ss"), "Four Seasons Miami", "Stay22 without aid searches title plus place")
expect(query(strippedStay22, "aid") == nil, "Foreign Stay22 aid is not kept")

let strippedLink = BookingLinkBuilder.withoutForeignAffiliate(
    "https://www.stay22.com/allez/booking?aid=other&link=https%3A%2F%2Fwww.booking.com%2Fhotel%2Fus%2Ffour-seasons.html"
)
expectEqual(
    strippedLink,
    "https://www.booking.com/hotel/us/four-seasons.html",
    "Stay22 link= original is kept without the other creator's aid"
)

let strippedAmazon = BookingLinkBuilder.withoutForeignAffiliate(
    "https://www.amazon.com/dp/B0DEMO?tag=other-20&psc=1"
)
expect(query(strippedAmazon, "tag") == nil, "Amazon tag is stripped when saving someone else's spot")
expect(strippedAmazon.contains("psc=1"), "Non-tag Amazon params are kept")

expect(
    !BookingLinkBuilder.urlsEqual(
        "https://www.opentable.com/s?term=Lolas",
        "https://www.opentable.com/s?term=Lolas%20edited"
    ),
    "Different query strings are not equal"
)
expect(
    BookingLinkBuilder.urlsEqual(
        "https://www.opentable.com/s?term=Lolas&covers=2",
        "https://www.opentable.com/s?covers=2&term=Lolas"
    ),
    "Query item order does not matter"
)
expect(
    !BookingLinkBuilder.shouldReplace(
        current: "https://www.opentable.com/s?term=Lolas%20edited",
        lastGenerated: "https://www.opentable.com/s?term=Lolas",
        originalLink: ""
    ),
    "Edited search URL is not treated as the auto-filled one"
)

expect(
    !BookingLinkBuilder.isStay22SupportedHost("viator.com"),
    "Viator is not a Stay22 reuse host"
)
expect(
    !BookingLinkBuilder.isStay22SupportedHost("www.tripadvisor.com"),
    "Tripadvisor is not a Stay22 reuse host"
)
expect(
    BookingLinkBuilder.isStay22SupportedHost("www.airbnb.com"),
    "Airbnb stays a Stay22 reuse host"
)

let tripadvisor = BookingLinkBuilder.bookingURL(
    pill: "Book Now",
    title: "Four Seasons",
    originalLink: "https://www.tripadvisor.com/Hotel_Review-g34438-d123",
    place: BookingLinkBuilder.Place(locality: "Miami"),
    stay22AID: "abc",
    amazonTag: "",
    creatorHandle: "deena"
)
expect(hostPath(tripadvisor) == "www.stay22.com/allez/roam", "Tripadvisor original gets a generated Stay22 link")
expect(tripadvisor?.contains("tripadvisor.com") != true, "Tripadvisor URL is not reused")

let viator = BookingLinkBuilder.bookingURL(
    pill: "Book Now",
    title: "Boat tour",
    originalLink: "https://www.viator.com/tours/miami/123",
    place: nil,
    stay22AID: "abc",
    amazonTag: "",
    creatorHandle: "deena"
)
expect(hostPath(viator) == "www.stay22.com/allez/roam", "Viator original gets a generated Stay22 link")

if failed == 0 {
    print("All tests passed")
} else {
    print("\(failed) tests failed")
    exit(1)
}
