"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");

test("happy-path commands share one ride, archive it, and release participants", async () => {
  const state = { driver_approvals: { near: true, far: true }, drivers: {
    near: {
      identification: { name: "Jane Banda", vehicleMake: "Toyota", vehicleModel: "Corolla", vehicleColor: "Silver", plate: "ABC 123" },
      status: "available", location: { latitude: 0, longitude: 0, updatedAt: Date.now() },
    },
    far: {
      identification: { name: "Jane Banda", vehicleMake: "Toyota", vehicleModel: "Corolla", vehicleColor: "Silver", plate: "ABC 123" },
      status: "available", location: { latitude: 1, longitude: 1, updatedAt: Date.now() },
    },
  } };
  state.driver_presence = Object.fromEntries(["near", "far"].map((id) => [id, {
    lastSeenAt: Date.now(), connections: { session: { connectedAt: Date.now(), heartbeatAt: Date.now() } },
  }]));
  const history = {};
  let failCleanup = false;
  const read = (path) => path.split("/").filter(Boolean).reduce((v, key) => v?.[key], state);
  const write = (path, value) => {
    const keys = path.split("/");
    let node = state;
    for (const key of keys.slice(0, -1)) node = node[key] ||= {};
    if (value === null) delete node[keys.at(-1)];
    else node[keys.at(-1)] = value;
  };
  const db = { ref(path = "") {
    return {
      push: () => ({ key: "ride-1" }),
      orderByChild() {
        return this;
      },
      equalTo() {
        return this;
      },
      async get() {
        const value = read(path);
        return { exists: () => value !== undefined, val: () => value };
      },
      async update(updates) {
        for (const [key, value] of Object.entries(updates)) write(key, value);
      },
      async transaction(change) {
        assert.equal(path, "");
        if (failCleanup && history["ride-1"]) {
          failCleanup = false;
          throw new Error("Cleanup response lost");
        }
        const next = change(structuredClone(state));
        if (next !== undefined) {
          for (const key of Object.keys(state)) delete state[key];
          Object.assign(state, next);
        }
        return { committed: next !== undefined, snapshot: { val: () => state } };
      },
    };
  } };
  const original = Module._load;
  Module._load = function(id, ...args) {
    if (id === "firebase-admin/database") return { getDatabase: () => db };
    if (id === "firebase-admin/firestore") {
      return {
        getFirestore: () => ({ collection: () => ({ doc: (id) => ({
          async create(value) {
            if (history[id]) throw Object.assign(new Error("Already saved"), { code: 6 });
            history[id] = value;
          },
          async get() {
            return { exists: !!history[id], data: () => history[id] };
          },
        }) }) }),
      };
    }
    if (id === "firebase-admin/messaging") {
      return { getMessaging: () => ({
        async send() {
          throw new Error("No token should be sent");
        },
      }) };
    }
    return original.call(this, id, ...args);
  };
  try {
    const functions = require("../lib/index.js");
    const rider = { auth: { uid: "rider" } };
    const driver = { auth: { uid: "near" } };
    const input = {
      pickup: { latitude: 0, longitude: 0, address: "Pickup" },
      dropoff: { latitude: 1, longitude: 1, address: "Dropoff" },
    };
    await assert.rejects(functions.requestRideFunction.run(input, {}),
      (error) => error.code === "unauthenticated");
    await assert.rejects(functions.requestRideFunction.run({
      ...input, pickup: { ...input.pickup, latitude: 91 },
    }, rider), (error) => error.code === "invalid-argument");
    assert.deepEqual(await functions.requestRideFunction.run(input, rider),
      { rideId: "ride-1", status: "offered" });
    assert.equal(state.active_rides["ride-1"].driverId, "near");
    assert.equal(state.riderState.rider.activeRideId, "ride-1");
    assert.equal(state.drivers.near.activeRideId, "ride-1");
    const command = { rideId: "ride-1" };
    await assert.rejects(functions.acceptRideFunction.run(command, rider),
      (error) => error.code === "permission-denied");
    await assert.rejects(functions.startRideFunction.run(command, driver),
      (error) => error.code === "failed-precondition");
    await assert.rejects(functions.acceptRideFunction.run({ rideId: "../bad" }, driver),
      (error) => error.code === "invalid-argument");
    await functions.acceptRideFunction.run(command, driver);
    assert.equal(state.drivers.near.status, "busy");
    const acceptedAt = state.active_rides["ride-1"].acceptedAt;
    await functions.acceptRideFunction.run(command, driver);
    assert.equal(state.active_rides["ride-1"].acceptedAt, acceptedAt);
    await functions.arriveAtPickupFunction.run(command, driver);
    await functions.acceptRideFunction.run(command, driver);
    assert.equal(state.active_rides["ride-1"].status, "arrived");
    await functions.startRideFunction.run(command, driver);
    assert.equal(state.active_rides["ride-1"].status, "in_progress");
    state.active_rides["ride-1"].driverLocation = {
      latitude: 1, longitude: 1, updatedAt: Date.now(),
    };
    failCleanup = true;
    await assert.rejects(functions.completeRideFunction.run(command, driver), /Cleanup response lost/);
    const originalCompletion = structuredClone(history["ride-1"]);
    assert.equal(state.active_rides["ride-1"].status, "in_progress");
    assert.deepEqual(await functions.completeRideFunction.run(command, driver),
      { rideId: "ride-1", status: "completed" });
    assert.equal(history["ride-1"].status, "completed");
    assert.equal(history["ride-1"].driverDetails.name, "Jane Banda");
    assert.equal(history["ride-1"].driverDetails.plate, "ABC 123");
    assert.equal(Object.hasOwn(history["ride-1"], "driverLocation"), false);
    for (const key of ["createdAt", "acceptedAt", "arrivedAt", "startedAt", "completedAt"]) {
      assert.equal(typeof history["ride-1"][key], "number");
    }
    assert.equal(state.active_rides["ride-1"], undefined);
    assert.equal(state.riderState.rider.activeRideId, undefined);
    assert.equal(state.drivers.near.activeRideId, undefined);
    assert.equal(state.drivers.near.status, "available");
    assert.deepEqual(history["ride-1"], originalCompletion);
    state.drivers.near = { status: "busy", activeRideId: "new-ride" };
    state.riderState.rider = { activeRideId: "new-ride" };
    await functions.completeRideFunction.run(command, driver);
    assert.equal(state.drivers.near.activeRideId, "new-ride");
    assert.equal(state.drivers.near.status, "busy");
    assert.equal(state.riderState.rider.activeRideId, "new-ride");
    await assert.rejects(functions.completeRideFunction.run(command, rider),
      (error) => error.code === "not-found");
    delete state.riderState.rider.activeRideId;
    state.drivers = {};
    assert.deepEqual(await functions.requestRideFunction.run(input, rider),
      { rideId: "ride-1", status: "requested" });
  } finally {
    Module._load = original;
  }
});
