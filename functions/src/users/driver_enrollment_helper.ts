import { https } from "firebase-functions/v1";

export const enrollmentLimits: Record<string, number> = {
  firstName: 50, lastName: 49, phoneNumber: 32, vehicleMake: 50,
  vehicleModel: 50, vehicleYear: 4, vehicleColor: 50, plate: 20,
};

export function enrollmentFields(
  input: unknown, complete: boolean,
): Record<string, string> {
  if (!input || typeof input !== "object" || Array.isArray(input)) {
    throw new https.HttpsError("invalid-argument",
      "Enter registration details.");
  }
  const fields = input as Record<string, unknown>;
  if (Object.keys(fields).some((key) =>
    !Object.prototype.hasOwnProperty.call(enrollmentLimits, key))) {
    throw new https.HttpsError("invalid-argument",
      "Unexpected registration field.");
  }
  const result: Record<string, string> = {};
  for (const [key, limit] of Object.entries(enrollmentLimits)) {
    const value = fields[key];
    if (value === undefined && !complete) continue;
    if (typeof value !== "string" || value.trim().length > limit ||
      (complete && !value.trim())) {
      throw new https.HttpsError("invalid-argument", `Check ${key}.`);
    }
    result[key] = value.trim();
  }
  if (complete && (!/^\+?[0-9 ()-]{7,32}$/.test(result.phoneNumber) ||
    result.phoneNumber.replace(/\D/g, "").length < 7)) {
    throw new https.HttpsError("invalid-argument",
      "Enter a valid phone number.");
  }
  if (complete && (!/^\d{4}$/.test(result.vehicleYear) ||
    Number(result.vehicleYear) < 1900 ||
    Number(result.vehicleYear) > new Date().getUTCFullYear() + 1)) {
    throw new https.HttpsError("invalid-argument",
      "Enter a valid vehicle year.");
  }
  return result;
}
