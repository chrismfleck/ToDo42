#!/usr/bin/env node
"use strict";

const assert = require("assert/strict");
const privacy = require("./pair-privacy.js");

const privateV4 = "A1B2C3D4-E5F6-41D4-A716-446655440000";
const publicV5 = "11111111-2222-5333-8444-555555555555";
const publicV5Lower = publicV5.toLowerCase();

assert.equal(privacy.uuidVersion(privateV4), 4);
assert.equal(privacy.uuidVersion(publicV5), 5);
assert.equal(privacy.uuidVersion(`pair-${publicV5}`), 5);
assert.equal(privacy.uuidVersion("not-a-uuid"), 0);
assert.equal(privacy.uuidVersion(""), 0);

assert.equal(privacy.isHiddenPublicPairID(publicV5), true);
assert.equal(privacy.isHiddenPublicPairID(publicV5Lower), true);
assert.equal(privacy.isHiddenPublicPairID(`pair-${publicV5}`), true);
assert.equal(privacy.isHiddenPublicPairID(privateV4), false);
assert.equal(privacy.isHiddenPublicPairID(privateV4.toLowerCase()), false);
assert.equal(privacy.isHiddenPublicPairID("demo-pair"), false);

assert.equal(privacy.allowsAnonymousPublicAccess(publicV5), true);
assert.equal(privacy.allowsAnonymousPublicAccess(`pair-${publicV5Lower}`), true);
assert.equal(privacy.allowsAnonymousPublicAccess("demo-pair"), true);
assert.equal(privacy.allowsAnonymousPublicAccess("DEMO-PAIR"), true);
assert.equal(privacy.allowsAnonymousPublicAccess(privateV4), false);
assert.equal(privacy.allowsAnonymousPublicAccess(""), false);
assert.equal(privacy.allowsAnonymousPublicAccess("281089"), false);
assert.equal(privacy.allowsAnonymousPublicAccess("preview"), false);

{
  const crypto = require("crypto");
  const digest = crypto.createHash("sha256").update("save4two.public.pair.a1b2c3d4-e5f6-41d4-a716-446655440000", "utf8").digest();
  const bytes = Buffer.from(digest.subarray(0, 16));
  bytes[6] = (bytes[6] & 0x0f) | 0x50;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = bytes.toString("hex");
  const derived = `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
  assert.equal(privacy.uuidVersion(derived), 5);
  assert.equal(privacy.allowsAnonymousPublicAccess(derived.toUpperCase()), true);
}

console.log("pair privacy tests ok");
