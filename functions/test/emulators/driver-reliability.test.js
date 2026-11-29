"use strict";
const { test, before, after, beforeEach } = require("node:test");
const assert = require("node:assert/strict");
const { PROJECT, assertEmulatorTarget } = require("../../scripts/emulator-safety");
// Refuse production endpoints before importing any Firebase SDK or backend code.
assertEmulatorTarget(process.env);
const { initializeApp, deleteApp } = require("firebase-admin/app");
const { getDatabase } = require("firebase-admin/database");
const { getFirestore } = require("firebase-admin/firestore");

// Independent SDK connections exercise server conflicts, rather than only the
// in-process transaction queue on one connection. No production data or FCM.
const options = { projectId: PROJECT, databaseURL: "https://" + PROJECT + "-default-rtdb.firebaseio.com" };
const apps = [initializeApp(options), initializeApp(options, "offline"), initializeApp(options, "matching")];
const db = getDatabase(apps[0]);
const offlineDb = getDatabase(apps[1]);
const matchingDb = getDatabase(apps[2]);
const firestore = getFirestore(apps[0]);
const { setDriverAvailability } = require("../../lib/drivers/set_availability_helper");
const { matchDriver } = require("../../lib/rides/matching_helper");

const ride = (id = "ride-one", riderId = "rider-one") => ({
  rideId: id, riderId, status: "requested", createdAt: 1,
  pickup: { latitude: 0, longitude: 0, address: "Pickup" },
  dropoff: { latitude: 1, longitude: 1, address: "Dropoff" },
});
const driver = (latitude) => ({
  status: "available", location: { latitude, longitude: 0, updatedAt: 100 },
  geohash: "synthetic", metadata: { retained: true },
});
async function seed(far = true) {
  assertEmulatorTarget(process.env);
  await db.ref().set({
    drivers: { near: driver(0), ...(far ? { far: driver(1) } : {}) },
    active_rides: { "ride-one": ride() },
    riderState: { "rider-one": { activeRideId: "ride-one" } },
    unrelated: { retained: true },
  });
}
async function state() {
  return (await db.ref().get()).val();
}

before(async () => {
  await firestore.doc("users/near").set({ role: ["driver"] });
});
beforeEach(async () => seed());
after(async () => {
  try {
    assertEmulatorTarget(process.env);
    await db.ref().set(null);
    await firestore.doc("users/near").delete();
  } finally {
    await Promise.all(apps.map((app) => deleteApp(app)));
  }
});

test("offline committed first excludes that driver and selects the next candidate", async () => {
  await setDriverAvailability("near", {}, "offline", offlineDb);
  assert.equal(await matchDriver(ride(), matchingDb), "offered");
  const current = await state();
  assert.equal(current.drivers.near.status, "offline");
  assert.equal(current.drivers.near.activeRideId, undefined);
  assert.equal(current.active_rides["ride-one"].driverId, "far");
  assert.equal(current.drivers.far.activeRideId, "ride-one");
});

test("assignment committed first rejects offline without touching the offer", async () => {
  await matchDriver(ride(), matchingDb);
  await assert.rejects(setDriverAvailability("near", {}, "offline", offlineDb),
    (error) => error.code === "failed-precondition");
  const current = await state();
  assert.equal(current.drivers.near.status, "offered");
  assert.equal(current.drivers.near.activeRideId, "ride-one");
  assert.equal(current.active_rides["ride-one"].driverId, "near");
});

test("simultaneous offline and matching always leave consistent winners (12 races)", async () => {
  for (let attempt = 0; attempt < 12; attempt++) {
    await seed();
    const [offline, matching] = await Promise.allSettled([
      setDriverAvailability("near", {}, "offline", offlineDb),
      matchDriver(ride(), matchingDb),
    ]);
    assert.equal(matching.status, "fulfilled");
    assert.equal(matching.value, "offered");
    const current = await state();
    const winner = current.active_rides["ride-one"].driverId;
    assert.equal(current.drivers[winner].status, "offered");
    assert.equal(current.drivers[winner].activeRideId, "ride-one");
    if (winner === "near") {
      assert.equal(offline.status, "rejected");
      assert.equal(offline.reason.code, "failed-precondition");
    } else {
      assert.equal(winner, "far");
      assert.equal(offline.status, "fulfilled");
      assert.equal(current.drivers.near.status, "offline");
      assert.equal(current.drivers.near.activeRideId, undefined);
    }
    assert.deepEqual(current.unrelated, { retained: true });
    assert.deepEqual(current.drivers.near.metadata, { retained: true });
  }
});

test("two rides competing for one driver cannot both reserve that driver", async () => {
  await seed(false);
  const other = ride("ride-two", "rider-two");
  await db.ref().update({
    "active_rides/ride-two": other,
    "riderState/rider-two/activeRideId": "ride-two",
  });
  const outcomes = await Promise.all([matchDriver(ride(), matchingDb), matchDriver(other, offlineDb)]);
  assert.deepEqual(outcomes.sort(), ["offered", "requested"]);
  const current = await state();
  const assigned = Object.values(current.active_rides).filter((item) => item.driverId === "near");
  assert.equal(assigned.length, 1);
  assert.equal(current.drivers.near.activeRideId, assigned[0].rideId);
  assert.equal(current.drivers.near.status, "offered");
});

test("two matchers for the same ride do not reserve a second driver", async () => {
  const results = await Promise.all([matchDriver(ride(), matchingDb), matchDriver(ride(), offlineDb)]);
  assert.deepEqual(results, ["offered", "offered"]);
  const current = await state();
  const assigned = Object.values(current.drivers).filter((item) => item.activeRideId === "ride-one");
  assert.equal(assigned.length, 1);
});

test("concurrent location metadata survives going offline", async () => {
  const location = { latitude: 2, longitude: 3, updatedAt: 200 };
  await Promise.all([
    setDriverAvailability("near", {}, "offline", offlineDb),
    matchingDb.ref("drivers/near/location").set(location),
  ]);
  const current = await state();
  assert.equal(current.drivers.near.status, "offline");
  assert.deepEqual(current.drivers.near.location, location);
  assert.deepEqual(current.drivers.near.metadata, { retained: true });
});
