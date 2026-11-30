"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const { registerDriverFunction, getDriverEnrollmentFunction,
  saveDriverEnrollmentDraftFunction } = require("../lib/users/register_driver_callable");

test("all enrollment endpoints require authentication and bind drafts to the current account", async () => {
  for (const endpoint of [registerDriverFunction, getDriverEnrollmentFunction, saveDriverEnrollmentDraftFunction]) {
    await assert.rejects(endpoint.run({}, {}), (error) => error.code === "unauthenticated");
    await assert.rejects(endpoint.run({ accountUid: "other" }, { auth: { uid: "driver", token: {} } }),
      (error) => error.code === "unauthenticated");
  }
});

test("credentials or an empty request cannot grant driver access", async () => {
  await assert.rejects(registerDriverFunction.run({ accountUid: "driver", fields: {} },
    { auth: { uid: "driver", token: {} } }), (error) => error.code === "invalid-argument");
});
