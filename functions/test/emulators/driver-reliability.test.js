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
const { expireDisconnectedDrivers } = require("../../lib/drivers/connection_health_helper");

const ride = (id = "ride-one", riderId = "rider-one") => ({
  rideId: id, riderId, status: "requested", createdAt: Date.now(),
  pickup: { latitude: 0, longitude: 0, address: "Pickup" },
  dropoff: { latitude: 1, longitude: 1, address: "Dropoff" },
});
const driver = (latitude) => ({
  identification: { name: "Jane Banda", vehicleMake: "Toyota", vehicleModel: "Corolla", vehicleColor: "Silver", plate: "ABC 123" },
  status: "available", location: { latitude: latitude / 100, longitude: 0, updatedAt: Date.now() },
  geohash: "synthetic", metadata: { retained: true },
});
async function seed(far = true) {
  assertEmulatorTarget(process.env);
  await db.ref().set({
    driver_approvals: { near: true, far: true },
    drivers: { near: driver(0), ...(far ? { far: driver(1) } : {}) },
    driver_presence: Object.fromEntries(["near", "far"].map((id) => [id, {
      lastSeenAt: Date.now(), connections: { session: { connectedAt: Date.now(), heartbeatAt: Date.now() } },
    }])),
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
beforeEach(async () => {
  await seed();
  await firestore.doc("rides/ride-one").delete();
});
after(async () => {
  try {
    assertEmulatorTarget(process.env);
    await db.ref().set(null);
    await firestore.doc("users/near").delete();
    await firestore.doc("rides/ride-one").delete();
  } finally {
    await Promise.all(apps.map((app) => deleteApp(app)));
  }
});

test("signup enrollment grants role and authority and respects operator revocation", async () => {
  const { registerDriverFunction } = require("../../lib/users/register_driver_callable");
  const context = { auth: { uid: "near", token: { email: "driver@example.test" } } };
  const enrollment = { accountUid: "near", fields: {
    firstName: "Preserved", lastName: "Banda", phoneNumber: "+265991234567",
    vehicleMake: "Toyota", vehicleModel: "Corolla", vehicleYear: "2020",
    vehicleColor: "Silver", plate: "ABC123",
  } };
  await db.ref("driver_approvals/near").remove();
  await firestore.doc("users/near").set({ role: ["rider"], firstName: "Preserved" });
  try {
    await registerDriverFunction.run(enrollment, context);
    await registerDriverFunction.run(enrollment, context);
    const profile = (await firestore.doc("users/near").get()).data();
    assert.deepEqual(profile.role, ["rider", "driver"]);
    assert.equal(profile.firstName, "Preserved");
    assert.equal(profile.driverApprovalStatus, "approved");
    assert.equal((await db.ref("driver_approvals/near").get()).val(), true);
    await db.ref("driver_approvals/near").set(false);
    await assert.rejects(registerDriverFunction.run(enrollment, context), (e) => e.code === "permission-denied");
    assert.equal((await db.ref("driver_approvals/near").get()).val(), false);
    await firestore.doc("users/near").update({ driverApprovalStatus: "revoked" });
    await assert.rejects(registerDriverFunction.run(enrollment, context), (e) => e.code === "permission-denied");
  } finally {
    await firestore.doc("users/near").set({ role: ["driver"] });
    await firestore.doc("driver_enrollments/near").delete();
  }
});

test("approval is required for going online and matching even for legacy available drivers", async () => {
  await db.ref("driver_approvals").remove();
  await assert.rejects(setDriverAvailability("near", {}, "available", offlineDb),
    (error) => error.code === "permission-denied");
  assert.equal(await matchDriver(ride(), matchingDb), "requested");
  await db.ref("driver_approvals/near").set(true);
  assert.equal(await matchDriver(ride(), matchingDb), "offered");
  assert.equal((await state()).active_rides["ride-one"].driverId, "near");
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

test("matching excludes disconnected, stale-heartbeat and stale-location drivers", async () => {
  for (const unhealthy of ["disconnected", "stale-heartbeat", "stale-location"]) {
    await seed();
    if (unhealthy === "disconnected") await db.ref("driver_presence/near/connections").remove();
    if (unhealthy === "stale-heartbeat") {
      await db.ref("driver_presence/near/connections/session/heartbeatAt").set(Date.now() - 46_000);
    }
    if (unhealthy === "stale-location") await db.ref("drivers/near/location/updatedAt").set(Date.now() - 46_000);
    assert.equal(await matchDriver(ride(), matchingDb), "offered");
    assert.equal((await state()).active_rides["ride-one"].driverId, "far", unhealthy);
  }
});

test("grace cleanup preserves active trips and a concurrent healthy reconnect", async () => {
  const old = Date.now() - 120_000;
  await db.ref().update({
    "driver_presence/near": { lastSeenAt: old },
    "driver_presence/far": { lastSeenAt: old },
    "drivers/assigned": { status: "busy", activeRideId: "trip" },
    "driver_presence/assigned": { lastSeenAt: old },
    "active_rides/trip": { status: "in_progress", driverId: "assigned" },
  });
  const fresh = Date.now();
  await matchingDb.ref("driver_presence/far").set({
    lastSeenAt: fresh, connections: { reconnected: { connectedAt: fresh, heartbeatAt: fresh } },
  });
  await expireDisconnectedDrivers(offlineDb);
  const current = await state();
  assert.equal(current.drivers.near.status, "offline");
  assert.equal(current.drivers.far.status, "available");
  assert.deepEqual(current.drivers.assigned, { status: "busy", activeRideId: "trip" });
  assert.equal(current.active_rides.trip.status, "in_progress");
});

const { cancelRide, expireRideOffers } = require("../../lib/rides/end_ride_helper");
const { transitionRide } = require("../../lib/rides/transition_ride_helper");

test("matching snapshots only public driver identification and keeps it stable", async () => {
  await db.ref("drivers/near/identification/privatePhone").set("not-for-riders");
  await matchDriver(ride(), matchingDb);
  const original = (await state()).active_rides["ride-one"].driverDetails;
  assert.deepEqual(original, {
    driverId: "near", name: "Jane Banda", vehicleMake: "Toyota", vehicleModel: "Corolla",
    vehicleColor: "Silver", plate: "ABC 123",
  });
  await db.ref("drivers/near/identification/plate").set("NEW 456");
  assert.deepEqual((await state()).active_rides["ride-one"].driverDetails, original);
});

test("unmatched searches expire, release the rider, and cannot be matched later", async () => {
  await db.ref("active_rides/ride-one/createdAt").set(Date.now() - 120_001);
  await matchDriver(ride(), matchingDb);
  assert.equal((await state()).active_rides["ride-one"].status, "requested");
  await expireRideOffers(offlineDb);
  const current = await state();
  assert.equal(current.active_rides["ride-one"].status, "expired");
  assert.equal(current.riderState?.["rider-one"]?.activeRideId, undefined);
  assert.equal(current.drivers.near.activeRideId, undefined);
  assert.deepEqual(current.unrelated, { retained: true });
  await matchDriver(ride(), matchingDb);
  assert.equal((await state()).active_rides["ride-one"].status, "expired");
});

test("search sweep preserves fresh searches and newer rider assignments", async () => {
  await expireRideOffers(offlineDb);
  assert.equal((await state()).active_rides["ride-one"].status, "requested");
  await db.ref("active_rides/ride-one/createdAt").set(Date.now() - 120_001);
  await db.ref("riderState/rider-one/activeRideId").set("newer-ride");
  await expireRideOffers(offlineDb);
  assert.equal((await state()).riderState["rider-one"].activeRideId, "newer-ride");
});

test("search sweep racing matching preserves the offered assignment", async () => {
  await Promise.all([expireRideOffers(offlineDb), matchDriver(ride(), matchingDb)]);
  const current = await state();
  assert.equal(current.active_rides["ride-one"].status, "offered");
  assert.equal(current.drivers.near.activeRideId, "ride-one");
  assert.equal(current.riderState["rider-one"].activeRideId, "ride-one");
});

test("search expiry racing cancellation leaves a terminal ride and freed slot", async () => {
  await db.ref("active_rides/ride-one/createdAt").set(Date.now() - 120_001);
  await Promise.all([expireRideOffers(offlineDb), cancelRide("rider-one", "ride-one", matchingDb)]);
  const current = await state();
  assert.ok(["expired", "cancelled"].includes(current.active_rides["ride-one"].status));
  assert.equal(current.riderState?.["rider-one"]?.activeRideId, undefined);
});

test("only the rider can cancel; repeating cancellation preserves freed slots", async () => {
  await matchDriver(ride(), matchingDb);
  await assert.rejects(cancelRide("other", "ride-one", offlineDb),
    (e) => e.code === "permission-denied");
  await cancelRide("rider-one", "ride-one", offlineDb);
  await cancelRide("rider-one", "ride-one", offlineDb);
  const current = await state();
  assert.equal(current.active_rides["ride-one"].status, "cancelled");
  assert.equal(current.drivers.near.activeRideId, undefined);
  assert.equal(current.drivers.near.status, "available");
  assert.equal(current.riderState?.["rider-one"]?.activeRideId, undefined);
  assert.deepEqual(current.unrelated, { retained: true });
});

test("cancellation before matching prevents reservation", async () => {
  await cancelRide("rider-one", "ride-one", offlineDb);
  await matchDriver(ride(), matchingDb);
  const current = await state();
  assert.equal(current.active_rides["ride-one"].status, "cancelled");
  assert.equal(current.drivers.near.activeRideId, undefined);
});

test("cancellation racing acceptance cannot revive the ride", async () => {
  await matchDriver(ride(), matchingDb);
  await Promise.allSettled([
    cancelRide("rider-one", "ride-one", offlineDb),
    transitionRide("near", "ride-one", "offered", "accepted", "acceptedAt"),
  ]);
  const current = await state();
  assert.equal(current.active_rides["ride-one"].status, "cancelled");
  assert.equal(current.drivers.near.activeRideId, undefined);
  await assert.rejects(
    transitionRide("near", "ride-one", "offered", "accepted", "acceptedAt"),
    (e) => e.code === "failed-precondition");
});

test("cancellation racing trip start leaves a consistent winner", async () => {
  await matchDriver(ride(), matchingDb);
  await db.ref("active_rides/ride-one").update({ status: "arrived", acceptedAt: 2, arrivedAt: 3 });
  await db.ref("drivers/near/status").set("busy");
  const results = await Promise.allSettled([
    cancelRide("rider-one", "ride-one", offlineDb),
    transitionRide("near", "ride-one", "arrived", "in_progress", "startedAt"),
  ]);
  const current = await state();
  const status = current.active_rides["ride-one"].status;
  assert.ok(["cancelled", "in_progress"].includes(status));
  assert.equal(results.filter((r) => r.status === "fulfilled").length, 1);
  assert.equal(current.drivers.near.activeRideId, status === "in_progress" ? "ride-one" : undefined);
  if (status === "in_progress") {
    await assert.rejects(cancelRide("rider-one", "ride-one", offlineDb),
      (e) => e.code === "failed-precondition");
  }
});

test("late accept releases the driver and resumes searching before the scheduled sweep", async () => {
  await matchDriver(ride(), matchingDb);
  await db.ref("active_rides/ride-one").update({
    offerExpiresAt: Date.now() - 1,
    driverLocation: { latitude: 0, longitude: 0, updatedAt: Date.now() },
  });
  await assert.rejects(
    transitionRide("near", "ride-one", "offered", "accepted", "acceptedAt"),
    (e) => e.code === "failed-precondition");
  const current = await state();
  assert.equal(current.active_rides["ride-one"].status, "requested");
  assert.equal(current.active_rides["ride-one"].driverLocation, undefined);
  assert.equal(current.drivers.near.activeRideId, undefined);
});

test("expiry releases stale offers, preserves accepted rides, and keeps disconnected drivers offline", async () => {
  await matchDriver(ride(), matchingDb);
  await db.ref("active_rides/ride-one/offerExpiresAt").set(Date.now() - 1);
  await db.ref("driver_presence/near/connections").remove();
  await expireRideOffers(offlineDb);
  let current = await state();
  assert.equal(current.active_rides["ride-one"].status, "requested");
  assert.equal(current.drivers.near.status, "offline");
  await seed();
  await matchDriver(ride(), matchingDb);
  await transitionRide("near", "ride-one", "offered", "accepted", "acceptedAt");
  await db.ref("active_rides/ride-one/offerExpiresAt").set(Date.now() - 1);
  await expireRideOffers(offlineDb);
  current = await state();
  assert.equal(current.active_rides["ride-one"].status, "accepted");
  assert.equal(current.drivers.near.activeRideId, "ride-one");
});


test("repeated and concurrent trip actions preserve their original timestamps", async () => {
  await matchDriver(ride(), matchingDb);
  for (const [expected, next, timestamp] of [
    ["offered", "accepted", "acceptedAt"],
    ["accepted", "arrived", "arrivedAt"],
    ["arrived", "in_progress", "startedAt"],
  ]) {
    const results = await Promise.all([
      transitionRide("near", "ride-one", expected, next, timestamp),
      transitionRide("near", "ride-one", expected, next, timestamp),
    ]);
    assert.equal(results.length, 2);
    const original = (await state()).active_rides["ride-one"][timestamp];
    await transitionRide("near", "ride-one", expected, next, timestamp);
    assert.equal((await state()).active_rides["ride-one"][timestamp], original);
  }
  await transitionRide("near", "ride-one", "offered", "accepted", "acceptedAt");
  assert.equal((await state()).active_rides["ride-one"].status, "in_progress");
  await assert.rejects(
    transitionRide("other", "ride-one", "offered", "accepted", "acceptedAt"),
    (e) => e.code === "permission-denied");
});

test("concurrent completion saves once and old retries preserve newer assignments", async () => {
  await matchDriver(ride(), matchingDb);
  await transitionRide("near", "ride-one", "offered", "accepted", "acceptedAt");
  await transitionRide("near", "ride-one", "accepted", "arrived", "arrivedAt");
  await transitionRide("near", "ride-one", "arrived", "in_progress", "startedAt");
  await Promise.all([
    transitionRide("near", "ride-one", "in_progress", "completed", "completedAt"),
    transitionRide("near", "ride-one", "in_progress", "completed", "completedAt"),
  ]);
  const history = (await firestore.doc("rides/ride-one").get()).data();
  assert.equal(history.status, "completed");
  assert.equal((await state()).active_rides?.["ride-one"], undefined);
  await db.ref().update({
    "drivers/near/activeRideId": "new-ride",
    "drivers/near/status": "busy",
    "riderState/rider-one/activeRideId": "new-ride",
  });
  await transitionRide("near", "ride-one", "in_progress", "completed", "completedAt");
  const current = await state();
  assert.equal(current.drivers.near.activeRideId, "new-ride");
  assert.equal(current.drivers.near.status, "busy");
  assert.equal(current.riderState["rider-one"].activeRideId, "new-ride");
  assert.deepEqual((await firestore.doc("rides/ride-one").get()).data(), history);
  await assert.rejects(
    transitionRide("other", "ride-one", "in_progress", "completed", "completedAt"),
    (e) => e.code === "not-found");
});

const { declineRide } = require("../../lib/rides/end_ride_helper");
const { reserveRide } = require("../../lib/rides/reserve_ride_helper");
const { completeRide, recoverCompletions } = require("../../lib/rides/completion_helper");
const { retryRequestedRides } = require("../../lib/rides/retry_matching_trigger");

test("12 simultaneous reservations create one ride and replay its ID without overwriting the route", async () => {
  const input = { pickup: ride().pickup, dropoff: ride().dropoff };
  const results = await Promise.all(Array.from({ length: 12 }, (_, index) =>
    reserveRide("new-rider", input, index % 2 ? offlineDb : matchingDb)));
  assert.equal(new Set(results.map((r) => r.rideId)).size, 1);
  const id = results[0].rideId;
  const current = await state();
  assert.equal(current.riderState["new-rider"].activeRideId, id);
  assert.equal(Object.values(current.active_rides).filter((r) => r.riderId === "new-rider").length, 1);
  await assert.rejects(reserveRide("new-rider", {
    ...input, dropoff: { ...input.dropoff, address: "Different" },
  }, offlineDb), (error) => error.code === "failed-precondition");
  assert.deepEqual((await state()).active_rides[id].dropoff, input.dropoff);
});

test("a requested ride matches when a driver becomes available later, within a 5 km radius", async () => {
  await db.ref("drivers").remove();
  assert.equal(await matchDriver(ride(), matchingDb), "requested");
  await db.ref("drivers/near").set(driver(100)); // ~111 km: deliberately outside the service radius.
  await retryRequestedRides(matchingDb);
  assert.equal((await state()).active_rides["ride-one"].status, "requested");
  await db.ref("drivers/near/location").set({ latitude: 0, longitude: 0, updatedAt: Date.now() });
  await retryRequestedRides(matchingDb);
  assert.equal((await state()).active_rides["ride-one"].driverId, "near");
});

test("declined and expired offers advance to different drivers without releasing the rider", async () => {
  await matchDriver(ride(), matchingDb);
  await declineRide("near", "ride-one", offlineDb);
  await retryRequestedRides(matchingDb);
  let current = await state();
  assert.equal(current.active_rides["ride-one"].driverId, "far");
  assert.equal(current.drivers.near.activeRideId, undefined);
  assert.equal(current.riderState["rider-one"].activeRideId, "ride-one");
  await declineRide("near", "ride-one", offlineDb); // Old receipt cannot decline far's offer.
  assert.equal((await state()).active_rides["ride-one"].driverId, "far");
  await db.ref("active_rides/ride-one/offerExpiresAt").set(Date.now() - 1);
  await expireRideOffers(offlineDb);
  await retryRequestedRides(matchingDb);
  current = await state();
  assert.equal(current.active_rides["ride-one"].status, "requested");
  assert.equal(current.active_rides["ride-one"].driverId, undefined);
  assert.deepEqual(current.active_rides["ride-one"].attemptedDriverIds, { near: true, far: true });
});

test("three unsuccessful offers end the search and free both participants", async () => {
  await db.ref("drivers/third").set(driver(2));
  await db.ref("driver_approvals/third").set(true);
  await db.ref("driver_presence/third").set({
    lastSeenAt: Date.now(), connections: { session: { connectedAt: Date.now(), heartbeatAt: Date.now() } },
  });
  for (const uid of ["near", "far", "third"]) {
    await retryRequestedRides(matchingDb);
    assert.equal((await state()).active_rides["ride-one"].driverId, uid);
    await declineRide(uid, "ride-one", offlineDb);
  }
  const current = await state();
  assert.equal(current.active_rides["ride-one"].status, "expired");
  assert.equal(current.riderState?.["rider-one"]?.activeRideId, undefined);
  assert.equal(current.drivers.third.activeRideId, undefined);
  await declineRide("third", "ride-one", offlineDb);
  assert.equal((await state()).active_rides["ride-one"].endedAt,
    current.active_rides["ride-one"].endedAt);
});

test("completion recovery finishes after process loss before history or cleanup, preserving newer slots", async () => {
  for (const crashAt of [1, 2]) {
    await seed();
    await firestore.doc("rides/ride-one").delete();
    await matchDriver(ride(), matchingDb);
    await transitionRide("near", "ride-one", "offered", "accepted", "acceptedAt");
    await transitionRide("near", "ride-one", "accepted", "arrived", "arrivedAt");
    await transitionRide("near", "ride-one", "arrived", "in_progress", "startedAt");
    let calls = 0;
    const interruptedDb = { ref(path = "") {
      const ref = path ? db.ref(path) : db.ref();
      if (path) return ref;
      return { async transaction(...args) {
        calls++;
        if (calls === 2 && crashAt === 2) throw new Error("Process stopped before cleanup");
        const result = await ref.transaction(...args);
        if (calls === 1 && crashAt === 1) throw new Error("Process stopped after staging");
        return result;
      } };
    } };
    await assert.rejects(completeRide("near", "ride-one", interruptedDb), /Process stopped/);
    const pending = (await state()).ride_completions["ride-one"];
    assert.equal((await firestore.doc("rides/ride-one").get()).exists, crashAt === 2);
    await db.ref().update({
      "drivers/near/activeRideId": "new-ride", "drivers/near/status": "busy",
      "riderState/rider-one/activeRideId": "new-ride",
    });
    await recoverCompletions(matchingDb); // No mobile completion retry.
    await recoverCompletions(offlineDb);
    const current = await state();
    assert.equal(current.active_rides?.["ride-one"], undefined);
    assert.equal(current.ride_completions?.["ride-one"], undefined);
    assert.equal(current.drivers.near.activeRideId, "new-ride");
    assert.equal(current.drivers.near.status, "busy");
    assert.equal(current.riderState["rider-one"].activeRideId, "new-ride");
    assert.equal((await firestore.doc("rides/ride-one").get()).data().completedAt, pending.completedAt);
  }
});

test("decline resumes search and repeated declines preserve a new assignment", async () => {
  await matchDriver(ride(), matchingDb);
  await assert.rejects(declineRide("other", "ride-one", offlineDb), (e) => e.code === "permission-denied");
  await declineRide("near", "ride-one", offlineDb);
  let current = await state();
  assert.equal(current.active_rides["ride-one"].status, "requested");
  assert.equal(current.drivers.near.activeRideId, undefined);
  assert.equal(current.riderState?.["rider-one"]?.activeRideId, "ride-one");
  await db.ref("drivers/near").update({ activeRideId: "new-ride", status: "busy" });
  await declineRide("near", "ride-one", offlineDb);
  current = await state();
  assert.equal(current.drivers.near.activeRideId, "new-ride");
  assert.equal(current.drivers.near.status, "busy");
});

test("decline racing acceptance leaves one consistent winner", async () => {
  await matchDriver(ride(), matchingDb);
  const results = await Promise.allSettled([
    declineRide("near", "ride-one", offlineDb),
    transitionRide("near", "ride-one", "offered", "accepted", "acceptedAt"),
  ]);
  assert.equal(results.filter((r) => r.status === "fulfilled").length, 1);
  const current = await state();
  const accepted = current.active_rides["ride-one"].status === "accepted";
  assert.equal(current.drivers.near.activeRideId, accepted ? "ride-one" : undefined);
  assert.equal(current.drivers.near.status, accepted ? "busy" : "available");
});

test("offer cleanup clears orphaned slots but preserves accepted trips", async () => {
  await db.ref().update({
    "drivers/near/status": "offered", "drivers/near/activeRideId": "missing",
  });
  await expireRideOffers(offlineDb);
  let current = await state();
  assert.equal(current.drivers.near.status, "offline");
  assert.equal(current.drivers.near.activeRideId, undefined);
  await seed();
  await matchDriver(ride(), matchingDb);
  await transitionRide("near", "ride-one", "offered", "accepted", "acceptedAt");
  await db.ref("drivers/near/status").set("offered");
  await expireRideOffers(offlineDb);
  current = await state();
  assert.equal(current.drivers.near.activeRideId, "ride-one");
  assert.equal(current.active_rides["ride-one"].status, "accepted");
});
