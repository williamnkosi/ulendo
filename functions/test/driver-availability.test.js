"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");

test("availability commands authorize drivers and preserve location and assignments", async () => {
  let driver = {
    identification: { name: "Jane Banda", vehicleMake: "Toyota", vehicleModel: "Corolla", vehicleColor: "Silver", plate: "ABC 123" },
    status: "offline",
    location: { latitude: 0, longitude: 0, updatedAt: 100 },
    fcmToken: "token",
    geohash: "s000",
  };
  let role = ["driver"];
  let approved = true;
  const writes = [];
  let beforeCommit;
  let uncached = false;
  const original = Module._load;
  Module._load = function(id, ...args) {
    if (id === "firebase-admin/database") {
      return { getDatabase: () => ({ ref(path) {
        if (path === "driver_approvals/driver-1") return { get: async () => ({ val: () => approved }) };
        assert.equal(path, "drivers/driver-1");
        return {
          async transaction(change) {
            if (uncached) change(null);
            let next = change(driver);
            if (beforeCommit) {
              beforeCommit();
              beforeCommit = undefined;
              next = change(driver);
            }
            if (next === undefined) {
              return { committed: false, snapshot: { val: () => driver } };
            }
            writes.push({ status: next?.status });
            driver = next;
            return { committed: true, snapshot: { val: () => driver } };
          },
        };
      } }) };
    }
    if (id === "firebase-admin/firestore") {
      return { getFirestore: () => ({ collection(name) {
        assert.equal(name, "users");
        return { doc(uid) {
          assert.equal(uid, "driver-1");
          return { async get() {
            return { data: () => ({ role }) };
          } };
        } };
      } }) };
    }
    return original.call(this, id, ...args);
  };
  try {
    const { goOnlineFunction } = require("../lib/drivers/go_online_callable.js");
    const { goOfflineFunction } = require("../lib/drivers/go_offline_callable.js");
    const context = { auth: { uid: "driver-1" } };
    for (const fn of [goOnlineFunction, goOfflineFunction]) {
      await assert.rejects(fn.run({}, {}), (e) => e.code === "unauthenticated");
      await assert.rejects(fn.run({ driverId: "other" }, context), (e) => e.code === "invalid-argument");
      role = ["rider"];
      await assert.rejects(fn.run({}, context), (e) => e.code === "permission-denied");
      role = ["driver"];
    }
    for (const value of [null, false, "true"]) {
      approved = value;
      await assert.rejects(goOnlineFunction.run({}, context), (e) => e.code === "permission-denied");
    }
    approved = true;
    const location = driver.location;
    assert.deepEqual(await goOnlineFunction.run({}, context), { driverId: "driver-1", status: "available" });
    assert.equal(driver.location, location);
    assert.equal(driver.fcmToken, "token");
    assert.equal(driver.geohash, "s000");
    assert.deepEqual(await goOfflineFunction.run(null, context), { driverId: "driver-1", status: "offline" });
    for (const status of ["offered", "busy"]) {
      driver.status = status;
      for (const fn of [goOnlineFunction, goOfflineFunction]) {
        await assert.rejects(fn.run({}, context), (e) => e.code === "failed-precondition");
      }
      assert.equal(driver.status, status);
    }
    driver.status = "offline";
    driver.activeRideId = "ride-1";
    for (const fn of [goOnlineFunction, goOfflineFunction]) {
      await assert.rejects(fn.run({}, context), (e) => e.code === "failed-precondition");
    }
    delete driver.activeRideId;
    const identification = driver.identification;
    delete driver.identification;
    await assert.rejects(goOnlineFunction.run({}, context),
      (e) => e.code === "failed-precondition" && e.message.includes("vehicle details"));
    driver.identification = identification;
    driver.location = undefined;
    await assert.rejects(goOnlineFunction.run({}, context), (e) => e.code === "failed-precondition");
    driver.location = { latitude: 91, longitude: 0, updatedAt: 100 };
    await assert.rejects(goOnlineFunction.run({}, context), (e) => e.code === "failed-precondition");
    assert.deepEqual(writes, [{ status: "available" }, { status: "offline" }]);
    for (const fn of [goOnlineFunction, goOfflineFunction]) {
      driver = { status: "available", location, fcmToken: "token", identification };
      beforeCommit = () => {
        driver = { ...driver, status: "offered", activeRideId: "race-winner" };
      };
      await assert.rejects(fn.run({}, context), (e) => e.code === "failed-precondition");
      assert.equal(driver.status, "offered");
      assert.equal(driver.activeRideId, "race-winner");
      assert.equal(writes.length, 2, "a retried availability command must not overwrite an assignment");
    }
    driver = { status: "offline", location, identification, customMetadata: { retained: true } };
    uncached = true;
    await goOnlineFunction.run({}, context);
    assert.equal(driver.status, "available");
    assert.deepEqual(driver.customMetadata, { retained: true });
  } finally {
    Module._load = original;
  }
});
