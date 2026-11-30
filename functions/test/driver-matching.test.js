"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");

test("matching revalidates candidates and commits ride and driver together", async () => {
  const request = (id = "ride-1") => ({
    rideId: id, riderId: "rider", status: "requested", createdAt: Date.now(),
    pickup: { latitude: 0, longitude: 0, address: "Pickup" },
    dropoff: { latitude: 1, longitude: 1, address: "Dropoff" },
  });
  const available = (latitude) => ({
    identification: { name: "Jane Banda", vehicleMake: "Toyota", vehicleModel: "Corolla", vehicleColor: "Silver", plate: "ABC 123" },
    status: "available", location: { latitude: latitude / 100, longitude: 0, updatedAt: Date.now() },
    fcmToken: "token-" + latitude, custom: { retained: true },
  });
  let state;
  let beforeCommit;
  let retry;
  let failNotification = false;
  let invalidToken = false;
  let refreshedDuringSend = false;
  const messages = [];
  const reset = () => {
    state = {
      driver_approvals: { near: true, far: true },
      drivers: { near: available(0), far: available(1) },
      driver_presence: Object.fromEntries(["near", "far"].map((id) => [id, {
        lastSeenAt: Date.now(), connections: { session: { connectedAt: Date.now(), heartbeatAt: Date.now() } },
      }])),
      active_rides: { "ride-1": request() },
      riderState: { rider: { activeRideId: "ride-1" } },
      unrelated: { retained: true },
    };
    beforeCommit = undefined;
    retry = undefined;
    messages.length = 0;
  };
  reset();
  const db = { ref(path = "") {
    if (path === "drivers") {
      return { orderByChild: () => ({ equalTo: () => ({ get: async () => ({ val: () => state.drivers }) }) }) };
    }
    if (path.startsWith("drivers/")) {
      const id = path.split("/")[1];
      return { async transaction(change) {
        state.drivers[id] = change(structuredClone(state.drivers[id]));
        return { committed: true };
      } };
    }
    assert.equal(path, "");
    return { async transaction(change) {
      // Realtime Database can first call the handler with uncached null.
      assert.equal(change(null), null);
      if (beforeCommit) beforeCommit();
      let next = change(structuredClone(state));
      if (retry) {
        retry();
        next = change(structuredClone(state));
      }
      state = next;
      return { committed: true, snapshot: { val: () => state } };
    } };
  } };
  const original = Module._load;
  Module._load = function(id, ...args) {
    if (id === "firebase-admin/messaging") {
      return { getMessaging: () => ({ async send(message) {
        messages.push(message);
        if (invalidToken) {
          if (refreshedDuringSend) state.drivers.near.fcmToken = "new-token";
          throw Object.assign(new Error("Invalid token"), { code: "messaging/registration-token-not-registered" });
        }
        if (failNotification) throw new Error("Synthetic notification failure");
      } }) };
    }
    return original.call(this, id, ...args);
  };
  try {
    const { matchDriver } = require("../lib/rides/matching_helper.js");
    assert.equal(await matchDriver(request(), db), "offered");
    assert.equal(state.active_rides["ride-1"].driverId, "near");
    assert.equal(state.drivers.near.activeRideId, "ride-1");
    assert.equal(state.drivers.near.status, "offered");
    assert.deepEqual(state.active_rides["ride-1"].driverDetails,
      { driverId: "near", ...state.drivers.near.identification });
    assert.deepEqual(state.drivers.near.custom, { retained: true });
    assert.deepEqual(state.unrelated, { retained: true });
    assert.equal(messages.length, 1);
    assert.equal(await matchDriver(request(), db), "offered");
    assert.equal(messages.length, 1, "replaying matching must not send a second offer");

    for (const invalid of [
      { status: "offline" }, { status: "busy", activeRideId: "other" },
      { status: "available", activeRideId: "other" },
      { location: { latitude: 91, longitude: 0 } },
    ]) {
      reset();
      beforeCommit = () => {
        Object.assign(state.drivers.near, invalid);
      };
      assert.equal(await matchDriver(request(), db), "offered");
      assert.equal(state.active_rides["ride-1"].driverId, "far", "skip a stale candidate and try another");
      assert.equal(state.drivers.near.activeRideId, invalid.activeRideId);
      assert.equal(messages[0].token, "token-1");
    }

    reset();
    retry = () => {
      delete state.driver_approvals.near;
    };
    assert.equal(await matchDriver(request(), db), "offered");
    assert.equal(state.active_rides["ride-1"].driverId, "far", "revocation must survive transaction retries");

    reset();
    state.driver_approvals = {};
    assert.equal(await matchDriver(request(), db), "requested");
    assert.equal(messages.length, 0);

    reset();
    retry = () => {
      state.drivers.near.status = "offline";
    };
    assert.equal(await matchDriver(request(), db), "offered");
    assert.equal(state.active_rides["ride-1"].driverId, "far");
    assert.deepEqual(messages.map((m) => m.token), ["token-1"], "only the final committed choice is notified");

    reset();
    beforeCommit = () => {
      state.drivers.near.status = "offline"; state.drivers.far.status = "offline";
    };
    assert.equal(await matchDriver(request(), db), "requested");
    assert.equal(state.active_rides["ride-1"].driverId, undefined);
    assert.equal(messages.length, 0);

    reset();
    beforeCommit = () => {
      delete state.active_rides["ride-1"];
    };
    assert.equal(await matchDriver(request(), db), "requested");
    assert.equal(state.drivers.near.status, "available");

    reset();
    failNotification = true;
    assert.equal(await matchDriver(request(), db), "offered");
    assert.equal(state.drivers.near.activeRideId, "ride-1", "FCM failure cannot undo a committed assignment");
    failNotification = false;
    for (const refreshed of [false, true]) {
      reset();
      invalidToken = true;
      refreshedDuringSend = refreshed;
      assert.equal(await matchDriver(request(), db), "offered");
      assert.equal(state.drivers.near.fcmToken, refreshed ? "new-token" : undefined);
      assert.equal(state.drivers.near.activeRideId, "ride-1");
    }
    invalidToken = false;
    for (const unhealthy of ["missing", "disconnected", "stale-heartbeat", "stale-location", "future-location",
      "missing-identification", "invalid-plate"]) {
      reset();
      beforeCommit = () => {
        if (unhealthy === "missing") delete state.driver_presence.near;
        if (unhealthy === "disconnected") delete state.driver_presence.near.connections;
        if (unhealthy === "stale-heartbeat") state.driver_presence.near.connections.session.heartbeatAt = Date.now() - 46_000;
        if (unhealthy === "stale-location") state.drivers.near.location.updatedAt = Date.now() - 46_000;
        if (unhealthy === "future-location") state.drivers.near.location.updatedAt = Date.now() + 60_000;
        if (unhealthy === "missing-identification") delete state.drivers.near.identification;
        if (unhealthy === "invalid-plate") state.drivers.near.identification.plate = "";
      };
      assert.equal(await matchDriver(request(), db), "offered");
      assert.equal(state.active_rides["ride-1"].driverId, "far", unhealthy);
    }
  } finally {
    Module._load = original;
  }
});
