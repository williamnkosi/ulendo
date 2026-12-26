"use strict";
const { test, before, after, beforeEach } = require("node:test");
const assert = require("node:assert/strict");
const { denied } = require("../support/denied");
const fs = require("node:fs");
const path = require("node:path");
const { ROOT, PROJECT, assertEmulatorTarget } = require("../../scripts/emulator-safety");
// Guard BEFORE importing SDKs or creating bypass/clear contexts.
assertEmulatorTarget(process.env);
const { initializeTestEnvironment, assertSucceeds } = require("@firebase/rules-unit-testing");
const { doc, getDoc, setDoc, deleteDoc, collection, getDocs, query, where, orderBy, limit } = require("firebase/firestore");
const { ref, onValue, set, remove, update, serverTimestamp, onDisconnect, goOffline, goOnline } = require("firebase/database");
// onValue cancellation retains the permission code that get() loses.
const get = (target) => new Promise((resolve, reject) => {
  onValue(target, resolve, reject, { onlyOnce: true });
});
let env;
const owner = "driver-owner";
const actors = [{ name: "unauthenticated", uid: null }, { name: "unrelated", uid: "unrelated" }];
const ctx = (uid) => uid ? env.authenticatedContext(uid) : env.unauthenticatedContext();
before(async () => {
  env = await initializeTestEnvironment({
    projectId: PROJECT,
    database: { host: "127.0.0.1", port: 19000,
      rules: fs.readFileSync(path.join(ROOT, "database.rules.json"), "utf8") },
    firestore: { host: "127.0.0.1", port: 18080,
      rules: fs.readFileSync(path.join(ROOT, "firestore.rules"), "utf8") },
  });
});
beforeEach(async () => {
  assertEmulatorTarget(process.env);
  await env.clearDatabase();
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (admin) => {
    assert.equal((await get(ref(admin.database()))).val(), null, "RTDB reset must remove previous test data");
    for (const name of ["users", "rides", "_rideHistoryCursors"]) {
      assert.equal((await getDocs(collection(admin.firestore(), name))).empty, true,
        "Firestore reset must remove previous " + name + " records");
    }
    await set(ref(admin.database(), "drivers/" + owner), {
      status: "offline", location: { latitude: 0, longitude: 0, updatedAt: 100 },
    });
    await setDoc(doc(admin.firestore(), "users/" + owner), {
      firstName: "Synthetic", lastName: "Owner", phoneNumber: "", profileImageUrl: "", role: ["driver"],
    });
    await set(ref(admin.database(), "riderState/rider-owner"), {
      activeRideId: "legacy-synthetic",
    });
    await set(ref(admin.database(), "active_rides/legacy-synthetic"), {
      rideId: "legacy-synthetic", riderId: "rider-owner", driverId: owner, status: "offered",
      pickup: { lat: 0, lng: 0 }, dropoff: { lat: 1, lng: 1 },
    });
    for (const key of ["trip_state/rides/ride-one", "trip_state/riderActive/rider-owner",
      "trip_state/offers/offer-one", "trip_state/commandReceipts/rider-owner/cmd-one",
      "trip_state/work/work-one", "driver_presence/" + owner, "trip_locations/ride-one"]) {
      await set(ref(admin.database(), key), { synthetic: true });
    }
    await setDoc(doc(admin.firestore(), "rides/ride-one"), {
      rideId: "ride-one", riderId: "rider-owner", driverId: owner, status: "completed", completedAt: 1000,
    });
    await setDoc(doc(admin.firestore(), "_rideHistoryCursors/cursor-one"), { synthetic: true });
  });
});
test("isolation probe leaves unexpected records for the next reset to remove", async () => {
  await env.withSecurityRulesDisabled(async (admin) => {
    await set(ref(admin.database(), "isolation-probe/unexpected"), { synthetic: true });
    await setDoc(doc(admin.firestore(), "users/isolation-probe"), { synthetic: true });
    assert.equal((await get(ref(admin.database(), "isolation-probe/unexpected"))).exists(), true);
    assert.equal((await getDoc(doc(admin.firestore(), "users/isolation-probe"))).exists(), true);
  });
});
after(async () => {
  if (env) {
    try {
      assertEmulatorTarget(process.env);
      await env.clearDatabase();
      await env.clearFirestore();
    } finally {
      await env.cleanup();
    }
  }
});
test("Firestore owner can edit profile fields but cannot create, delete or change authority", async () => {
  const own = doc(ctx(owner).firestore(), "users/" + owner);
  await assertSucceeds(getDoc(own));
  await assertSucceeds(setDoc(own, { firstName: "Changed" }, { merge: true }));
  for (const data of [{ role: ["admin"] }, { driverApprovalStatus: "approved" }, { uid: "other" },
    { createdAt: new Date() }, { firstName: 123 }, { firstName: "x".repeat(101) }]) {
    await denied(setDoc(own, data, { merge: true }));
  }
  await denied(deleteDoc(own));
  const fresh = doc(ctx("new-user").firestore(), "users/new-user");
  await denied(setDoc(fresh, { role: ["driver"] }));
  await denied(setDoc(fresh, { firstName: "New" }));
});
test("RTDB owner cannot change backend-owned status, assignment or approval", async () => {
  const own = ref(ctx(owner).database(), "drivers/" + owner + "/status");
  await assertSucceeds(get(own));
  await denied(set(own, "available"));
  await denied(remove(own));
  const db = ctx(owner).database();
  await denied(set(ref(db, "drivers/" + owner + "/activeRideId"), "forged"));
  await denied(remove(ref(db, "drivers/" + owner)));
  await denied(set(ref(db, "drivers/" + owner), { status: "available" }));
  await denied(update(ref(db, "drivers/" + owner), { status: "available", fcmToken: "token" }));
  await denied(set(ref(db, "drivers/" + owner + "/unknown"), true));
  for (const uid of [owner, "unrelated", null]) {
    const target = ref(ctx(uid).database(), "driver_approvals/" + owner);
    await denied(set(target, true));
    await denied(remove(target));
    await denied(get(target));
  }
  await denied(update(ref(db, "drivers/" + owner), { fcmToken: "token", fcmTokenUpdatedAt: serverTimestamp() }));
  await env.withSecurityRulesDisabled(async (admin) => {
    await update(ref(admin.database(), "drivers/" + owner), { fcmToken: "legacy", fcmTokenUpdatedAt: 123 });
  });
  await denied(update(ref(db, "drivers/" + owner), { fcmToken: "changed" }));
  await denied(update(ref(db, "drivers/" + owner), { fcmTokenUpdatedAt: serverTimestamp() }));
  await assertSucceeds(update(ref(db, "drivers/" + owner), { geohash: "test", fcmToken: "legacy", fcmTokenUpdatedAt: 123 }));
  const record = (await get(ref(db, "drivers/" + owner))).val();
  delete record.fcmToken;
  delete record.fcmTokenUpdatedAt;
  await assertSucceeds(set(ref(db, "drivers/" + owner), record));
  await env.withSecurityRulesDisabled(async (admin) => {
    await set(ref(admin.database(), "drivers/" + owner + "/activeRideId"), "assigned");
  });
  await denied(remove(ref(db, "drivers/" + owner + "/activeRideId")));
  await denied(set(ref(db, "drivers/" + owner + "/activeRideId"), "other"));
});

test("driver identification is owner-editable; trip identification cannot be forged", async () => {
  const identity = { name: "Jane Banda", vehicleMake: "Toyota", vehicleModel: "Corolla",
    vehicleColor: "Silver", plate: "ABC 123" };
  const own = ref(ctx(owner).database(), "drivers/" + owner + "/identification");
  await assertSucceeds(set(own, identity));
  await assertSucceeds(get(own));
  await denied(set(own, { ...identity, plate: "" }));
  await denied(set(own, { ...identity, vehicleMake: 123 }));
  for (const uid of [null, "unrelated", "rider-owner"]) {
    const target = ref(ctx(uid).database(), "drivers/" + owner + "/identification");
    await denied(get(target));
    await denied(set(target, identity));
  }
  for (const uid of [owner, "rider-owner"]) {
    await denied(set(ref(ctx(uid).database(), "active_rides/legacy-synthetic/driverDetails"), identity));
  }
});
for (const actor of actors) {
  test("Firestore profile denies " + actor.name + " read/create-update/delete/list", async () => {
    const db = ctx(actor.uid).firestore();
    const profile = doc(db, "users/" + owner);
    await denied(getDoc(profile));
    await denied(setDoc(profile, { name: "Forbidden" }));
    await denied(deleteDoc(profile));
    await denied(getDocs(collection(db, "users")));
  });
  test("RTDB owner record denies " + actor.name + " read/write/delete/parent", async () => {
    const db = ctx(actor.uid).database();
    await denied(get(ref(db, "drivers/" + owner)));
    await denied(set(ref(db, "drivers/" + owner + "/status"), "forbidden"));
    await denied(remove(ref(db, "drivers/" + owner)));
    await denied(get(ref(db, "drivers")));
  });
  test("reserved v1 RTDB defaults deny " + actor.name + " individual and parent operations", async () => {
    const db = ctx(actor.uid).database();
    for (const key of ["trip_state/rides/ride-one", "trip_state/riderActive/rider-owner",
      "trip_state/offers/offer-one", "trip_state/commandReceipts/rider-owner/cmd-one",
      "trip_state/work/work-one", "driver_presence/" + owner, "trip_locations/ride-one"]) {
      await denied(get(ref(db, key)));
      await denied(set(ref(db, key), { synthetic: "forbidden" }));
      await denied(remove(ref(db, key)));
    }
    for (const key of ["trip_state", "driver_presence", "trip_locations"]) {
      await denied(get(ref(db, key)));
      await denied(set(ref(db, key), { forbidden: true }));
    }
  });
  test("reserved v1 Firestore defaults deny " + actor.name + " read/write/delete/list", async () => {
    const db = ctx(actor.uid).firestore();
    for (const name of ["rides", "_rideHistoryCursors"]) {
      const record = doc(db, name + "/" + (name === "rides" ? "ride-one" : "cursor-one"));
      await denied(getDoc(record));
      await denied(setDoc(record, { forbidden: true }));
      await denied(deleteDoc(record));
      await denied(getDocs(collection(db, name)));
    }
  });
}
test("unrelated users cannot read or write a live ride", async () => {
  const db = ctx("unrelated").database();
  const ride = ref(db, "active_rides/legacy-synthetic");
  await denied(get(ride));
  await denied(set(ride, { rideId: "legacy-synthetic", userId: "rider-owner",
    status: "pending", pickup: { lat: 0, lng: 0 }, dropoff: { lat: 1, lng: 1 } }));
  await denied(get(ref(db, "drivers/" + owner + "/location")));
});

test("completion work is server-only even for ride participants", async () => {
  await env.withSecurityRulesDisabled(async (admin) => {
    await set(ref(admin.database(), "ride_completions/legacy-synthetic"), {
      riderId: "rider-owner", driverId: owner, completedAt: 100,
    });
  });
  for (const uid of [null, "unrelated", "rider-owner", owner]) {
    const target = ref(ctx(uid).database(), "ride_completions/legacy-synthetic");
    await denied(get(target));
    await denied(set(target, { completedAt: 200 }));
    await denied(remove(target));
  }
});

test("rider can read their pointer but cannot change it or list other riders", async () => {
  const db = ctx("rider-owner").database();
  const pointer = ref(db, "riderState/rider-owner/activeRideId");
  assert.equal((await assertSucceeds(get(pointer))).val(), "legacy-synthetic");
  await assertSucceeds(get(ref(db, "riderState/rider-owner")));
  await denied(set(pointer, "forged-ride"));
  await denied(remove(pointer));
  await denied(set(ref(db, "riderState/rider-owner"), { activeRideId: "forged-ride" }));
  await denied(get(ref(db, "riderState")));
  for (const uid of [null, owner, "unrelated"]) {
    const other = ref(ctx(uid).database(), "riderState/rider-owner");
    await denied(get(other));
    await denied(set(other, { activeRideId: "forged-ride" }));
  }
});

test("an authenticated rider can read their empty pointer before their first trip", async () => {
  const pointer = ref(ctx("new-rider").database(), "riderState/new-rider/activeRideId");
  assert.equal((await assertSucceeds(get(pointer))).exists(), false);
});

test("live ride reads are limited to the rider and assigned driver", async () => {
  for (const uid of ["rider-owner", owner]) {
    const db = ctx(uid).database();
    const ride = ref(db, "active_rides/legacy-synthetic");
    await assertSucceeds(get(ride));
    await assertSucceeds(get(ref(db, "active_rides/legacy-synthetic/status")));
    await denied(set(ref(db, "active_rides/legacy-synthetic/status"), "completed"));
    await denied(remove(ride));
    await denied(get(ref(db, "active_rides")));
  }
  await denied(get(ref(ctx(null).database(), "active_rides/legacy-synthetic")));
  await env.withSecurityRulesDisabled(async (admin) => {
    await remove(ref(admin.database(), "active_rides/legacy-synthetic/driverId"));
  });
  await assertSucceeds(get(ref(ctx("rider-owner").database(), "active_rides/legacy-synthetic")));
  await denied(get(ref(ctx(owner).database(), "active_rides/legacy-synthetic")));
});

test("completed-trip document reads are participant-only and client writes remain denied", async () => {
  for (const uid of ["rider-owner", owner]) {
    const db = ctx(uid).firestore();
    const history = doc(db, "rides/ride-one");
    await assertSucceeds(getDoc(history));
    await denied(setDoc(history, {
      riderId: uid, driverId: owner, status: "completed",
    }));
    await denied(deleteDoc(history));
    await denied(getDocs(collection(db, "rides")));
  }
  for (const uid of [null, "unrelated"]) {
    await denied(getDoc(doc(ctx(uid).firestore(), "rides/ride-one")));
  }
  await env.withSecurityRulesDisabled(async (admin) => {
    await setDoc(doc(admin.firestore(), "rides/not-completed"), {
      riderId: "rider-owner", driverId: owner, status: "in_progress",
    });
  });
  await denied(getDoc(doc(ctx("rider-owner").firestore(), "rides/not-completed")));
});

test("completed-trip list queries are participant-only and bounded", async () => {
  const riderQuery = query(
    collection(ctx("rider-owner").firestore(), "rides"),
    where("riderId", "==", "rider-owner"),
    where("status", "==", "completed"),
    orderBy("completedAt", "desc"),
    limit(20),
  );
  const riderSnapshot = await assertSucceeds(getDocs(riderQuery));
  assert.deepEqual(riderSnapshot.docs.map((entry) => entry.id), ["ride-one"]);

  const driverQuery = query(
    collection(ctx(owner).firestore(), "rides"),
    where("driverId", "==", owner),
    where("status", "==", "completed"),
    orderBy("completedAt", "desc"),
    limit(20),
  );
  const driverSnapshot = await assertSucceeds(getDocs(driverQuery));
  assert.deepEqual(driverSnapshot.docs.map((entry) => entry.id), ["ride-one"]);

  for (const uid of [null, "unrelated"]) {
    const db = ctx(uid).firestore();
    await denied(getDocs(query(
      collection(db, "rides"),
      where("riderId", "==", "rider-owner"),
      where("status", "==", "completed"),
      orderBy("completedAt", "desc"),
      limit(20),
    )));
    await denied(getDocs(query(
      collection(db, "rides"),
      where("driverId", "==", owner),
      where("status", "==", "completed"),
      orderBy("completedAt", "desc"),
      limit(20),
    )));
  }

  await denied(getDocs(query(
    collection(ctx("rider-owner").firestore(), "rides"),
    where("riderId", "==", "rider-owner"),
    where("status", "==", "completed"),
    orderBy("completedAt", "desc"),
    limit(51),
  )));
});

test("only the assigned driver can publish live ride location", async () => {
  await env.withSecurityRulesDisabled(async (admin) => {
    await set(ref(admin.database(), "drivers/" + owner + "/activeRideId"), "legacy-synthetic");
  });
  const key = "active_rides/legacy-synthetic/driverLocation";
  const sample = { latitude: 0, longitude: 0, updatedAt: 200 };
  await assertSucceeds(set(ref(ctx(owner).database(), key), sample));
  for (const uid of [null, "unrelated", "rider-owner"]) {
    await denied(set(ref(ctx(uid).database(), key), sample));
  }
  await denied(set(ref(ctx(owner).database(), key), { ...sample, latitude: 91 }));
  await denied(set(ref(ctx(owner).database(), "active_rides/legacy-synthetic/status"), "completed"));
  await env.withSecurityRulesDisabled(async (admin) => {
    await remove(ref(admin.database(), "drivers/" + owner + "/activeRideId"));
  });
  await denied(set(ref(ctx(owner).database(), key), sample));
  await denied(set(ref(ctx(owner).database(), "active_rides/deleted-ride/driverLocation"), sample));
});

test("owner location writes accept the app schema and reject invalid coordinates", async () => {
  const location = ref(ctx(owner).database(), "drivers/" + owner + "/location");
  await assertSucceeds(set(location, { latitude: 0, longitude: 0, updatedAt: 200 }));
  await denied(set(location, { latitude: 91, longitude: 0, updatedAt: 200 }));
  await denied(set(location, { latitude: 0, longitude: 181, updatedAt: 200 }));
  await denied(set(location, { latitude: 0, longitude: 0 }));
  await denied(set(location, { latitude: 0, longitude: 0, updatedAt: "invalid" }));
});

test("presence permits owner server timestamps and denies forged timestamps and foreign access", async () => {
  const db = ctx(owner).database();
  const key = "driver_presence/" + owner;
  const own = ref(db, key);
  await assertSucceeds(set(own, {
    lastSeenAt: serverTimestamp(),
    connections: { session: { connectedAt: serverTimestamp(), heartbeatAt: serverTimestamp() } },
  }));
  await assertSucceeds(update(own, {
    "connections/session/heartbeatAt": serverTimestamp(), "lastSeenAt": serverTimestamp(),
  }));
  const saved = (await get(own)).val();
  assert.equal(typeof saved.connections.session.heartbeatAt, "number");
  for (const forged of ["invalid", Date.now() - 100_000, Date.now() + 100_000]) {
    await denied(update(own, { "connections/session/heartbeatAt": forged }));
    await denied(update(own, { lastSeenAt: forged }));
  }
  await denied(update(own, { "connections/session/connectedAt": serverTimestamp() }));
  await denied(update(own, { status: "available" }));
  await assertSucceeds(remove(ref(db, key + "/connections/session")));
  await denied(update(own, { "connections/session/heartbeatAt": serverTimestamp(), "lastSeenAt": serverTimestamp() }));
  for (const uid of [null, "unrelated"]) {
    const other = ref(ctx(uid).database(), key);
    await denied(get(other));
    await denied(set(other, { lastSeenAt: serverTimestamp() }));
    await denied(remove(other));
  }
});

test("server disconnect removes only its connection and records last-seen time", async () => {
  const client = ctx(owner).database();
  const key = "driver_presence/" + owner;
  const own = ref(client, key);
  await remove(own);
  await onDisconnect(own).update({ "connections/one": null, "lastSeenAt": serverTimestamp() });
  await set(own, {
    lastSeenAt: serverTimestamp(),
    connections: {
      one: { connectedAt: serverTimestamp(), heartbeatAt: serverTimestamp() },
      two: { connectedAt: serverTimestamp(), heartbeatAt: serverTimestamp() },
    },
  });
  const beforeDisconnect = (await get(own)).val().lastSeenAt;
  goOffline(client);
  try {
    await env.withSecurityRulesDisabled(async (admin) => {
      let presence;
      const deadline = Date.now() + 5_000;
      do {
        presence = (await get(ref(admin.database(), key))).val();
        if (!presence.connections?.one) break;
        await new Promise((resolve) => setTimeout(resolve, 20));
      } while (Date.now() < deadline);
      assert.equal(presence.connections?.one, undefined);
      assert.ok(presence.connections.two, "an older socket must not remove another connection");
      assert.ok(presence.lastSeenAt >= beforeDisconnect);
    });
  } finally {
    goOnline(client);
  }
});
