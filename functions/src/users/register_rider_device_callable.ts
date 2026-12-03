import "../config/firebase";
import { Firestore, getFirestore } from "firebase-admin/firestore";
import { https } from "firebase-functions/v1";
import { requireUid } from "../shared/validation_helper";
import {
  deviceFields, deviceId, registerDevice, unregisterDevice,
} from "../shared/device_registration_helper";

export const riderDeviceFields = deviceFields;
export const riderDeviceId = deviceId;
export function registerRiderDevice(
  uid: string, input: unknown, db: Firestore = getFirestore(),
) {
  return registerDevice("rider_devices", uid, input, db);
}
export function unregisterRiderDevice(
  uid: string, input: unknown, db: Firestore = getFirestore(),
) {
  return unregisterDevice("rider_devices", uid, input, db);
}
export const registerRiderDeviceFunction = https.onCall((data, context) =>
  registerRiderDevice(requireUid(context), data));
export const unregisterRiderDeviceFunction = https.onCall((data, context) =>
  unregisterRiderDevice(requireUid(context), data));
