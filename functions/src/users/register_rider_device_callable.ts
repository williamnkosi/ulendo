import "../config/firebase";
import { createHash } from "node:crypto";
import { FieldValue, Firestore, getFirestore } from "firebase-admin/firestore";
import { https } from "firebase-functions/v1";
import { requireUid } from "../shared/validation_helper";

type DeviceInput = {
  accountUid: string;
  token: string;
  registrationId: string;
  platform?: "android" | "ios";
  previousToken?: string;
};

export function riderDeviceFields(
  uid: string, input: unknown, registering: boolean,
): DeviceInput {
  const fields = input as Record<string, unknown> | null;
  if (fields?.accountUid !== uid) {
    throw new https.HttpsError("unauthenticated", "Account changed.");
  }
  const allowed = ["accountUid", "token", "registrationId",
    ...(registering ? ["platform", "previousToken"] : [])];
  const validToken = (value: unknown) => typeof value === "string" &&
    value.trim().length > 0 && value.length <= 4096;
  if (!fields || typeof fields !== "object" || Array.isArray(fields) ||
    Object.keys(fields).some((key) => !allowed.includes(key)) ||
    !validToken(fields.token) ||
    typeof fields.registrationId !== "string" ||
    !/^[A-Za-z0-9_-]{32,128}$/.test(fields.registrationId) ||
    (registering && !["android", "ios"].includes(fields.platform as string)) ||
    ("previousToken" in fields && !validToken(fields.previousToken))) {
    throw new https.HttpsError("invalid-argument", "Invalid device details.");
  }
  return fields as DeviceInput;
}

export function riderDeviceId(token: string): string {
  return createHash("sha256").update(token).digest("hex");
}

export async function registerRiderDevice(
  uid: string, input: unknown, db: Firestore = getFirestore(),
) {
  const fields = riderDeviceFields(uid, input, true);
  const ref = db.doc(`rider_devices/${riderDeviceId(fields.token)}`);
  const previous = fields.previousToken &&
    fields.previousToken !== fields.token ?
    db.doc(`rider_devices/${riderDeviceId(fields.previousToken)}`) : null;
  await db.runTransaction(async (transaction) => {
    await transaction.get(ref);
    const old = previous ? (await transaction.get(previous)).data() : undefined;
    transaction.set(ref, {
      uid, token: fields.token, registrationId: fields.registrationId,
      platform: fields.platform, updatedAt: FieldValue.serverTimestamp(),
    });
    if (previous && old?.uid === uid &&
      old.registrationId === fields.registrationId) {
      transaction.delete(previous);
    }
  });
  return { registered: true };
}

export async function unregisterRiderDevice(
  uid: string, input: unknown, db: Firestore = getFirestore(),
) {
  const fields = riderDeviceFields(uid, input, false);
  const ref = db.doc(`rider_devices/${riderDeviceId(fields.token)}`);
  const removed = await db.runTransaction(async (transaction) => {
    const old = (await transaction.get(ref)).data();
    if (old?.uid !== uid || old.registrationId !== fields.registrationId) {
      return false;
    }
    transaction.delete(ref);
    return true;
  });
  return { removed };
}

export const registerRiderDeviceFunction = https.onCall((data, context) =>
  registerRiderDevice(requireUid(context), data));
export const unregisterRiderDeviceFunction = https.onCall((data, context) =>
  unregisterRiderDevice(requireUid(context), data));
