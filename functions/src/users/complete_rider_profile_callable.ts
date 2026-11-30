import "../config/firebase";
import { Firestore, getFirestore } from "firebase-admin/firestore";
import { https } from "firebase-functions/v1";
import { requireUid } from "../shared/validation_helper";

export function riderProfileFields(input: unknown) {
  if (!input || typeof input !== "object" || Array.isArray(input)) {
    throw new https.HttpsError("invalid-argument", "Enter profile details.");
  }
  const fields = input as Record<string, unknown>;
  const keys = ["firstName", "lastName", "phoneNumber"];
  if (Object.keys(fields).some((key) => !keys.includes(key))) {
    throw new https.HttpsError("invalid-argument", "Unexpected profile field.");
  }
  const result: Record<string, string> = {};
  for (const key of keys) {
    const value = fields[key];
    if (typeof value !== "string" || !value.trim() ||
      value.length > (key === "phoneNumber" ? 32 : 100)) {
      throw new https.HttpsError("invalid-argument", `Check ${key}.`);
    }
    result[key] = value.trim();
  }
  for (const key of ["firstName", "lastName"]) {
    if (!/^[\p{L}\p{M} '\u2019-]+$/u.test(result[key]) ||
      !/\p{L}/u.test(result[key])) {
      throw new https.HttpsError("invalid-argument", `Check ${key}.`);
    }
  }
  const phone = result.phoneNumber;
  const digits = phone.replace(/\D/g, "");
  if (!/^\+?[0-9 ()-]+$/.test(phone) ||
    digits.length < 7 || digits.length > 15) {
    throw new https.HttpsError("invalid-argument",
      "Enter a valid phone number.");
  }
  result.phoneNumber = (phone.startsWith("+") ? "+" : "") + digits;
  return result;
}

export async function completeRiderProfile(
  uid: string, email: string, input: unknown,
  db: Firestore = getFirestore(),
) {
  const fields = riderProfileFields(input);
  const ref = db.doc(`users/${uid}`);
  await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(ref);
    const now = new Date();
    transaction.set(ref, {
      ...(!snapshot.exists ? {
        uid, email, role: [], profileImageUrl: "", createdAt: now,
      } : {}),
      ...fields, updatedAt: now,
    }, { merge: true });
  });
  return { saved: true };
}

export const completeRiderProfileFunction = https.onCall(
  async (data, context) => {
    const uid = requireUid(context);
    if (data?.accountUid !== uid) {
      throw new https.HttpsError("unauthenticated",
        "Account changed. Sign in again.");
    }
    if (Object.keys(data).some((key) =>
      !["accountUid", "fields"].includes(key))) {
      throw new https.HttpsError("invalid-argument",
        "Unexpected profile field.");
    }
    return completeRiderProfile(uid,
      context.auth?.token.email ?? "", data.fields);
  });
