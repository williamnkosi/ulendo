"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");

test("availability commands authorize drivers and preserve location and assignments", async () => {
  let driver = {
    status: "offline",
    location: { latitude: 0, longitude: 0, updatedAt: 100 },
    fcmToken: "token",
    geohash: "s000",
  };
  let role = ["driver"];
  const writes = [];
  const original = Module._load;
  Module._load = function(id, ...args) {
    if (id === "firebase-admin/database") {
      return { getDatabase: () => ({ ref(path) {
        assert.equal(path, "drivers/driver-1");
        return {
          async get() {
            return { val: () => driver };
          },
          async update(value) {
            writes.push(value);
            driver = { ...driver, ...value };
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
    driver.location = undefined;
    await assert.rejects(goOnlineFunction.run({}, context), (e) => e.code === "failed-precondition");
    driver.location = { latitude: 91, longitude: 0, updatedAt: 100 };
    await assert.rejects(goOnlineFunction.run({}, context), (e) => e.code === "failed-precondition");
    assert.deepEqual(writes, [{ status: "available" }, { status: "offline" }]);
  } finally {
    Module._load = original;
  }
});
