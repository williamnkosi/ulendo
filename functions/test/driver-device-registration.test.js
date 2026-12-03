"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const api = require("../lib/users/register_driver_device_callable");
const input = { accountUid: "driver", token: " opaque/token ", registrationId: "a".repeat(32), platform: "ios" };
const context = { auth: { uid: "driver", token: {} } };

for (const registering of [true, false]) {
  const callable = registering ? api.registerDriverDeviceFunction : api.unregisterDriverDeviceFunction;
  const helper = registering ? api.registerDriverDevice : api.unregisterDriverDevice;
  const valid = registering ? input : { accountUid: input.accountUid, token: input.token, registrationId: input.registrationId };
  test((registering ? "register" : "unregister") + " rejects auth and invalid payloads before database access", async () => {
    await assert.rejects(callable.run(valid, {}), (e) => e.code === "unauthenticated");
    await assert.rejects(callable.run({ ...valid, accountUid: "other" }, context), (e) => e.code === "unauthenticated");
    for (const bad of [null, [], {}, { ...valid, token: " " }, { ...valid, token: "x".repeat(4097) },
      { ...valid, token: 12 }, { ...valid, uid: "victim" }, { ...valid, registrationId: "../x" },
      { ...valid, registrationId: "x".repeat(129) }, { ...valid, accountUid: "other" },
      ...(registering ? [{ ...valid, platform: "web" }, { ...valid, previousToken: null },
        { ...valid, previousToken: "x".repeat(4097) }] : [{ ...valid, platform: "ios" }])]) {
      let touched = false;
      const db = { doc() {
        touched = true; throw new Error("must not access database");
      } };
      await assert.rejects(helper("driver", bad, db), (e) => ["invalid-argument", "unauthenticated"].includes(e.code));
      assert.equal(touched, false);
    }
  });
}
test("opaque tokens are preserved and hashed into safe document IDs", () => {
  assert.equal(api.driverDeviceFields("driver", input, true).token, input.token);
  assert.match(api.driverDeviceId(input.token), /^[a-f0-9]{64}$/);
  assert.notEqual(api.driverDeviceId(input.token), api.driverDeviceId(input.token.trim()));
});
