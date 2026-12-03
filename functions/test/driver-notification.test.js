"use strict";
const { test } = require("node:test");
const assert = require("node:assert/strict");
const { notifyDriverOffer } = require("../lib/rides/driver_notification_helper");
const { driverDeviceId } = require("../lib/users/register_driver_device_callable");
const marker = "a".repeat(32);
const ride = { rideId: "ride", pickup: { address: "Pickup" } };
function fixture(count = 1) {
  const records = new Map();
  const snapshot = (id, value, revision) => ({
    id, ref: { id }, data: () => value,
    updateTime: { revision, isEqual: (other) => revision === other.revision },
  });
  const add = (token, overrides = {}) => {
    const id = driverDeviceId(token);
    const old = records.get(id);
    records.set(id, snapshot(id, { uid: "driver", token, registrationId: marker,
      platform: "android", ...overrides }, (old?.updateTime.revision || 0) + 1));
  };
  for (let i = 0; i < count; i++) add("token-" + i);
  let lookupFailure = false;
  let cleanupFailure = false;
  const db = {
    collection(name) {
      assert.equal(name, "driver_devices");
      return { where(field, operator, uid) {
        assert.deepEqual([field, operator, uid], ["uid", "==", "driver"]);
        return { async get() {
          if (lookupFailure) throw new Error("lookup failure");
          return { docs: [...records.values()] };
        } };
      } };
    },
    async runTransaction(callback) {
      if (cleanupFailure) throw new Error("cleanup failure");
      return callback({ get: async (ref) => records.get(ref.id) || { data: () => undefined },
        delete: (ref) => records.delete(ref.id) });
    },
  };
  return { records, add, db, failLookup: () => lookupFailure = true, failCleanup: () => cleanupFailure = true };
}
test("multicast batches all distinct canonical devices, filters malformed/foreign records and preserves payload", async () => {
  const f = fixture(502);
  f.add("foreign", { uid: "other" });
  f.add("bad-marker", { registrationId: "bad" });
  f.add("bad-platform", { platform: "web" });
  f.add(" ");
  const calls = [];
  await notifyDriverOffer("driver", ride, f.db, { async sendEachForMulticast(message) {
    calls.push(message);
    return { responses: message.tokens.map(() => ({ success: true })), failureCount: 0 };
  } });
  assert.deepEqual(calls.map((m) => m.tokens.length), [500, 2]);
  assert.equal(new Set(calls.flatMap((m) => m.tokens)).size, 502);
  for (const call of calls) {
    assert.deepEqual(call.notification, { title: "New ride request", body: "Pickup" });
    assert.deepEqual(call.data, { rideId: "ride" });
  }
});
test("only permanent individual failures remove exact observed registrations", async () => {
  const codes = ["messaging/registration-token-not-registered", "messaging/invalid-registration-token",
    "messaging/invalid-argument", "messaging/internal-error", "messaging/authentication-error"];
  const f = fixture(codes.length);
  await notifyDriverOffer("driver", ride, f.db, { async sendEachForMulticast() {
    return { responses: codes.map((code) => ({ success: false, error: { code } })), failureCount: codes.length };
  } });
  assert.deepEqual([...f.records.values()].map((record) => record.data().token), ["token-2", "token-3", "token-4"]);
});
test("mixed batch responses clean the indexed device and retain total-failure batches", async () => {
  const f = fixture(1001);
  const batches = [];
  await notifyDriverOffer("driver", ride, f.db, { async sendEachForMulticast(message) {
    batches.push(message.tokens);
    if (batches.length === 1) throw new Error("unclassified batch failure");
    return { responses: message.tokens.map((token) => token === "token-999" ?
      { success: false, error: { code: "messaging/invalid-registration-token" } } :
      { success: true }), failureCount: batches.length === 2 ? 1 : 0 };
  } });
  assert.deepEqual(batches.map((tokens) => tokens.length), [500, 500, 1]);
  assert.equal(f.records.size, 1000);
  assert.equal(f.records.has(driverDeviceId("token-999")), false);
  for (const token of ["token-0", "token-499", "token-500", "token-998", "token-1000"]) {
    assert.equal(f.records.has(driverDeviceId(token)), true, token);
  }
});
test("late permanent errors preserve refresh, session replacement and ownership transfer", async () => {
  for (const changed of [{}, { registrationId: "b".repeat(32) }, { uid: "other" }]) {
    const f = fixture();
    await notifyDriverOffer("driver", ride, f.db, { async sendEachForMulticast() {
      f.add("token-0", changed);
      return { responses: [{ error: { code: "messaging/invalid-registration-token" } }], failureCount: 1 };
    } });
    assert.equal(f.records.size, 1);
  }
});
test("lookup, cleanup and total batch failure stay best effort; later batches still send", async () => {
  const missing = fixture(0);
  let calls = 0;
  const sender = { async sendEachForMulticast() {
    calls++; throw new Error("batch failure");
  } };
  await notifyDriverOffer("driver", ride, missing.db, sender);
  missing.failLookup();
  await notifyDriverOffer("driver", ride, missing.db, sender);
  assert.equal(calls, 0);
  const f = fixture(501);
  await notifyDriverOffer("driver", ride, f.db, sender);
  assert.equal(calls, 2);
  assert.equal(f.records.size, 501);
  const cleanup = fixture();
  cleanup.failCleanup();
  await notifyDriverOffer("driver", ride, cleanup.db, { async sendEachForMulticast() {
    return { responses: [{ error: { code: "messaging/invalid-registration-token" } }], failureCount: 1 };
  } });
  assert.equal(cleanup.records.size, 1);
});
