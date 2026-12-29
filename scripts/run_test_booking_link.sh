#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp /tmp/booking_link_test.XXXXXX.swift)"
{
  cat "$ROOT/ToDo42/BookingLinkBuilder.swift"
  echo
  cat "$ROOT/scripts/test_booking_link.swift"
} > "$TMP"
swift "$TMP"
rm -f "$TMP"
